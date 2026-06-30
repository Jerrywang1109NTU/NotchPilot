import SwiftUI
import UniformTypeIdentifiers

/// Morphs between the three notch states (collapsed pill → hover HUD bar → full panel). A single
/// continuous opaque NotchShape backdrop is ALWAYS opaque and only changes size/radius — so the
/// desktop never flashes through during the grow — and one SwiftUI spring drives everything.
struct NotchRootView: View {
    @EnvironmentObject var hover: HoverController
    @EnvironmentObject var config: AppConfig
    @EnvironmentObject var metrics: NotchMetrics
    @EnvironmentObject var loc: LocalizationManager
    @EnvironmentObject var shelf: FileShelfStore

    /// A file is being dragged over the collapsed pill (drives drag-to-open). Registered via SwiftUI
    /// `.onDrop` — NotchDrop's approach — because `registerForDraggedTypes` on an NSHostingView is
    /// unreliable (SwiftUI manages the hosting view's dragged types).
    @State private var dropTargeting = false

    private var state: NotchState { hover.state }

    /// A specific side-zone icon is being hovered → reveal its detail under the notch (and grow the
    /// pill to fit it). Hovering the notch center (no icon) stays at the subtle hover size, no reveal.
    /// Kept ≤ config.expandSize.height (80) so the cursor on the taller pill still sits inside
    /// `expandedScreenRect` and doesn't immediately collapse.
    private var revealing: Bool { state == .expanded && hover.hoveredZone != .none }

    private var size: CGSize {
        switch state {
        case .collapsed: return CGSize(width: metrics.notchWidth + config.sideZone * 2, height: metrics.notchHeight + 2)
        case .expanded:  return CGSize(width: metrics.notchWidth + config.sideZone * 2 + 20, height: metrics.notchHeight + (revealing ? 36 : 12))
        case .full:      return config.openSize
        }
    }
    private var shape: NotchShape {
        switch state {
        case .collapsed: return config.closedShape
        case .expanded:  return config.expandShape
        case .full:      return config.openShape
        }
    }

    /// CONTENT keeps the collapsed pill's WIDTH in the expanded state (so the side-zone dots/art stay
    /// aligned to the notch — the top row never shifts); only the HEIGHT grows on hover to fit the
    /// reveal row that drops below the notch.
    private var contentSize: CGSize {
        let w = metrics.notchWidth + config.sideZone * 2
        switch state {
        case .collapsed: return CGSize(width: w, height: metrics.notchHeight + 2)   // 2pt bottom hem, locked
        case .expanded:  return CGSize(width: w, height: metrics.notchHeight + (revealing ? 32 : 0))  // +reveal row when an icon is hovered
        case .full:      return config.openSize
        }
    }

    var body: some View {
        ZStack(alignment: .top) {
            // Continuous opaque backdrop — morphs, never disappears.
            shape
                .fill(state == .collapsed ? Color.black : Theme.panel)
                .overlay { if state != .collapsed { shape.stroke(Color.white.opacity(0.07), lineWidth: 1) } }
                .frame(width: size.width, height: size.height)

            // Content (clipped to the same morphing silhouette).
            ZStack(alignment: .top) {
                if state == .full {
                    OpenPanelView().transition(.opacity)
                } else {
                    // Collapsed AND expanded both show the pill — render ONE view (shared identity) so a
                    // file drag-to-open (collapsed→expanded) does NOT recreate the drop target mid-drag
                    // (which would drop `isTargeted` and cancel the open). Click (expanded) → full panel.
                    ClosedPillView()
                        .contentShape(shape)
                        .onTapGesture { if state == .expanded { hover.requestFull() } }
                        .onDrop(of: [.fileURL], isTargeted: $dropTargeting) { providers in
                            handleFileDrop(providers)
                            return true
                        }
                        .onChange(of: dropTargeting) { _, targeted in handleDropTargeting(targeted) }
                        .transition(.opacity)
                }
            }
            .frame(width: contentSize.width, height: contentSize.height)
            .clipShape(shape)

        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(.spring(response: 0.32, dampingFraction: 0.84), value: state)
        .animation(.spring(response: 0.3, dampingFraction: 0.86), value: hover.hoveredZone)   // grow/shrink as icons are hovered
        .environment(\.locale, loc.language.locale)   // language change re-renders via observed loc
    }

    // MARK: File drop (notch drag-to-open)

    /// A file drag entered/left the pill. Entering grows the pill (`.expanded`) as a drop affordance
    /// and holds it open; leaving (whether it dropped or aborted) clears the hold so it can collapse.
    private func handleDropTargeting(_ targeted: Bool) {
        #if DEBUG
        dropLog("targeting=\(targeted) state=\(state)")
        #endif
        if targeted {
            hover.openForDragHover()
        } else {
            hover.releaseHold()
        }
    }

    /// Files were dropped on the pill — add them to the shelf and open the full 文件 tray so the user
    /// sees them land. Copy is hopped to the main queue (the loader callback is off-main).
    private func handleFileDrop(_ providers: [NSItemProvider]) {
        #if DEBUG
        dropLog("DROP providers=\(providers.count)")
        #endif
        UserDefaults.standard.set(PanelTab.files.rawValue, forKey: "panelTab")
        hover.openForDrop()
        for provider in providers where provider.canLoadObject(ofClass: URL.self) {
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                guard let url, url.isFileURL else { return }
                DispatchQueue.main.async { shelf.add(urls: [url]) }
            }
        }
    }

    #if DEBUG
    /// Drop diagnostics → /tmp/notchpilot_drop.log (so a failed drag can be bisected: no lines = the
    /// window never received the drag; "targeting" but no "DROP" = drop-perform issue).
    private func dropLog(_ msg: String) {
        let line = "[\(Date().timeIntervalSince1970)] \(msg)\n"
        let url = URL(fileURLWithPath: "/tmp/notchpilot_drop.log")
        if let h = try? FileHandle(forWritingTo: url) {
            h.seekToEndOfFile(); h.write(Data(line.utf8)); try? h.close()
        } else {
            try? line.write(to: url, atomically: true, encoding: .utf8)
        }
    }
    #endif
}
