import AppKit
import SwiftUI
import Combine

/// Owns the notch panel and hosts the SwiftUI tree. The window stays at a fixed (open-sized)
/// frame; opening/closing is animated entirely in SwiftUI, so there is no window-frame
/// animation to fight the content spring or to expose the desktop mid-grow.
@MainActor
final class NotchWindowController {

    let panel: NotchPanel
    let metrics: NotchMetrics
    let hostingView: ShapedHostingView<AnyView>   // exposed so the silhouette hit-test can be wired
    private(set) var layout: NotchGeometry.Layout
    private let config: AppConfig
    private var cancellables = Set<AnyCancellable>()

    init(config: AppConfig) {
        self.config = config
        let L = NotchGeometry.resolve()
        layout = L
        metrics = NotchMetrics(L)
        let frame = NotchGeometry.windowFrame(L, openSize: config.openSize)
        panel = NotchPanel(frame)

        hostingView = ShapedHostingView(rootView: AnyView(EmptyView()))
        // Make the shaped hosting view the WINDOW's content view (not a subview of the default content
        // view). Critical: a plain parent content view returns ITSELF for any in-bounds point, so it
        // would swallow every click `ShapedHostingView.hitTest` declines (nil) — turning the whole
        // window frame into an invisible "glass wall" now that the collapsed panel is not click-through.
        // As the content view, the hosting view's hitTest governs window-level pass-through directly.
        panel.contentView = hostingView

        panel.setFrame(frame, display: true)
        // Click-through while collapsed (the persistent idle state) so the full-size window never blocks
        // the screen. `HoverController.setState` flips this off only for the transient open states, and
        // the notch file-drop is received by the separate `DropCatcher` window (see DropCatcher.swift).
        panel.ignoresMouseEvents = true
        panel.orderFrontRegardless()
        NotchSpacePinner.pin(panel)              // fix it across Mission Control Space swipes

        NotificationCenter.default.addObserver(
            self, selector: #selector(screensChanged),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)

        // Resize the window when the user tunes 刘海 size / open size in settings.
        config.$data
            .map { CGSize(width: $0.openWidth, height: $0.openHeight) }
            .removeDuplicates()
            .sink { [weak self] _ in self?.applyFrame() }
            .store(in: &cancellables)
    }

    func host<V: View>(_ view: V) {
        hostingView.rootView = AnyView(view)
    }

    /// Hover hot-zone (depends on the user's sideZone).
    var triggerZone: NSRect { NotchGeometry.triggerZone(layout, sideZone: config.sideZone) }

    /// The visible region in each open state (the window itself is always the full size).
    var fullScreenRect: NSRect { panel.frame }
    var expandedScreenRect: NSRect {
        let s = config.expandSize
        return NSRect(x: layout.centerX - s.width / 2, y: layout.topY - s.height, width: s.width, height: s.height)
    }

    private func applyFrame() {
        let frame = NotchGeometry.windowFrame(layout, openSize: config.openSize)
        panel.setFrame(frame, display: true)
    }

    @objc private func screensChanged() {
        // Entering/leaving a full-screen Space fires this with the SAME effective geometry; if the
        // target frame is unchanged, do NOT setFrame — a needless reposition mid-Space-swipe is what
        // made the panel look like it slid with the page. Only move when geometry truly changed.
        let L = NotchGeometry.resolve()
        let newFrame = NotchGeometry.windowFrame(L, openSize: config.openSize)
        guard newFrame != panel.frame else { return }
        layout = L
        metrics.update(L)
        panel.setFrame(newFrame, display: true)
        NotchSpacePinner.pin(panel)             // re-assert pinning after a screen reconfiguration
    }
}
