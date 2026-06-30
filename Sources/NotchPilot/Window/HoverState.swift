import AppKit
import SwiftUI

/// Three-stage notch state:
///   .collapsed — the pill on the notch (idle).
///   .expanded  — hover opens a wide, short HUD bar showing the key info (horizontal expand only).
///   .full      — clicking the expanded bar opens the full panel (dashboard / tabs).
enum NotchState: Equatable { case collapsed, expanded, full }

/// Which side-zone icon the cursor is over while the pill is hovered (`.expanded`). Drives the
/// per-icon reveal (left = album-art/first-provider, right = waveform/second-provider). `.none` =
/// over the notch center or off the pill → no reveal.
enum PillZone: Equatable { case none, left, right }

/// Drives the state from cursor position + clicks. Publishes `state`; the SwiftUI tree animates
/// the morph. The window frame is fixed at the full size, so this only flips `state` + click-through.
///
/// Opening: global+local `mouseMoved` monitors detect the cursor entering the trigger zone (the
/// collapsed panel is click-through, so SwiftUI `.onHover` can't be used) → `.expanded`.
/// Going full: a click in the expanded bar (`requestFull()`, wired from the SwiftUI tap).
/// Closing: a poll timer checks the cursor against the *current* visible region; it also honours a
/// short "hold" (e.g. the file tray keeps the panel open for 3s after each drop).
@MainActor
final class HoverController: ObservableObject {

    @Published private(set) var state: NotchState = .collapsed
    /// Which side-zone icon the cursor is over while `.expanded` (drives the per-icon hover reveal).
    @Published private(set) var hoveredZone: PillZone = .none

    /// For refresh cadence (open = any non-collapsed state).
    var isOpen: Bool { state != .collapsed }

    /// DEBUG: pin fully open regardless of cursor (for screenshots).
    func forceOpen() { forced = true; setState(.full) }
    /// DEBUG: pin the expanded HUD bar regardless of cursor (for screenshots).
    func forceExpand() { forced = true; setState(.expanded) }
    /// DEBUG: open the expanded HUD (collapse polling stays active).
    func testOpen() { expand() }
    private var forced = false

    private weak var ctrl: NotchWindowController?
    private var globalMonitor: Any?
    private var localMonitor: Any?
    private var pollTimer: Timer?
    private var lastInside = Date()
    private let exitGrace: TimeInterval = 0.4
    /// Longer leave-grace on the file tray, so the user can move away to grab a file in Finder and
    /// drag it back without the panel collapsing first. Capped at 5s per the user's request.
    private let fileDwellGrace: TimeInterval = 5
    /// Keep the panel open until at least this time (file-drop dwell, etc.).
    private var holdUntil = Date.distantPast

    init(_ ctrl: NotchWindowController) {
        self.ctrl = ctrl
        installMonitors()
    }

    deinit {
        if let g = globalMonitor { NSEvent.removeMonitor(g) }
        if let l = localMonitor { NSEvent.removeMonitor(l) }
    }

    // MARK: Opening (event-driven)

    private func installMonitors() {
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved]) { [weak self] _ in
            self?.evaluateOpen()
            self?.updateHoveredZone()
        }
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved]) { [weak self] event in
            self?.evaluateOpen()
            self?.updateHoveredZone()
            return event
        }
    }

    private func evaluateOpen() {
        guard !forced, state == .collapsed, let ctrl else { return }
        if NSPointInRect(NSEvent.mouseLocation, ctrl.triggerZone) {
            expand()
        }
    }

    /// While hovering (`.expanded`), figure out which side-zone icon the cursor is over so the pill can
    /// reveal only that icon's detail (song name / refresh time). The window is click-through in
    /// `.expanded`, so SwiftUI `.onHover` can't be used — we derive the zone from the global cursor.
    private func updateHoveredZone() {
        guard !forced, state == .expanded, let ctrl else {
            if hoveredZone != .none { hoveredZone = .none }
            return
        }
        let p = NSEvent.mouseLocation
        let z: PillZone = NSPointInRect(p, ctrl.leftZoneRect) ? .left
                        : NSPointInRect(p, ctrl.rightZoneRect) ? .right : .none
        if z != hoveredZone { hoveredZone = z }
    }

    /// collapsed → expanded (hover): the lightweight HUD bar. Kept cheap so the open is instant.
    private func expand() {
        guard state == .collapsed else { return }
        setState(.expanded)
        startCollapsePolling()
    }

    /// expanded → full (click): the full dashboard/panel. Wired from a SwiftUI tap on the HUD.
    func requestFull() {
        guard state == .expanded else { return }
        setState(.full)
    }

    /// A file drag is hovering the pill — grow it to `.expanded` as a "drop here" affordance and
    /// hold it open. Stops at `.expanded` (not `.full`) so the pill view keeps its identity and the
    /// SwiftUI `.onDrop` target isn't torn down mid-drag.
    func openForDragHover() {
        if state == .collapsed {
            setState(.expanded)
            startCollapsePolling()
        }
        holdOpen(seconds: 2)
    }

    /// Open straight to the full panel (e.g. from the menu bar). Collapses normally afterwards.
    func openFull() {
        if state != .full {
            setState(.full)
            startCollapsePolling()
        }
        holdOpen(seconds: 2)
    }

    /// Open straight to the full panel for a committed file drop, so the dropped file is visible in
    /// the 文件 tray. Holds it open briefly.
    func openForDrop() {
        if state != .full {
            setState(.full)
            startCollapsePolling()
        }
        holdOpen(seconds: 3)
    }

    /// Extend how long the panel stays open regardless of cursor (file-tray dwell).
    func holdOpen(seconds: TimeInterval) {
        holdUntil = max(holdUntil, Date().addingTimeInterval(seconds))
        lastInside = Date()
    }

    /// Clear any pending hold so the panel can collapse promptly (e.g. an aborted file drag that
    /// only opened the panel temporarily). The collapse poll then closes it after the normal grace.
    func releaseHold() {
        holdUntil = .distantPast
    }

    // MARK: Closing (poll-driven)

    private func startCollapsePolling() {
        pollTimer?.invalidate()
        lastInside = Date()
        let t = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.pollTick() }
        }
        RunLoop.main.add(t, forMode: .common)
        pollTimer = t
    }

    private func pollTick() {
        guard !forced, state != .collapsed, let ctrl else { return }
        let region = (state == .full) ? ctrl.fullScreenRect : ctrl.expandedScreenRect
        // On the file tray, leaving the panel keeps it open a bit longer (grab-a-file-and-return).
        let onFilesTab = state == .full && UserDefaults.standard.string(forKey: "panelTab") == "files"
        let grace = onFilesTab ? fileDwellGrace : exitGrace
        let inside = NSPointInRect(NSEvent.mouseLocation, region)
        if inside { lastInside = Date() }
        // `holdUntil` blocks collapse for its (short) window but — unlike before — does NOT keep
        // refreshing `lastInside`, so the grace clock runs from when the cursor actually left. That
        // caps total lingering at `grace` (≤5s on the file tray) instead of hold + grace stacking.
        let held = Date() < holdUntil
        if !inside && !held && Date().timeIntervalSince(lastInside) >= grace {
            collapse()
        }
    }

    private func collapse() {
        pollTimer?.invalidate()
        pollTimer = nil
        guard state != .collapsed else { return }
        setState(.collapsed)
    }

    private func setState(_ s: NotchState) {
        guard state != s else { return }
        state = s
        if s != .expanded, hoveredZone != .none { hoveredZone = .none }   // no reveal outside hover
        // Non-click-through ONLY in the `.full` state (when the user is actually interacting with the
        // panel). A full-size non-click-through window blocks the ENTIRE screen region it covers
        // (`hitTest` returning nil does NOT pass clicks through to other apps; only `ignoresMouseEvents`
        // does), so the hover-`.expanded` peek must STAY click-through — otherwise just hovering the
        // notch would block the area below it until it collapses. Opening to `.full` is triggered by a
        // CLICK on the notch (the `DropCatcher` window), and the notch file-drop lands there too.
        ctrl?.panel.ignoresMouseEvents = (s != .full)
        onStateChange?(s)
    }

    /// Notified when state changes (refresh cadence).
    var onStateChange: ((NotchState) -> Void)?
}
