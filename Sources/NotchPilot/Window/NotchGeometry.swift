import AppKit
import SwiftUI
import Combine

/// Detects the notched screen and computes the panel-window frame + hover hot-zone in
/// screen (bottom-left origin) coordinates.
///
/// The window is ALWAYS the open size (anchored flush to the screen top, centered on the
/// notch). The collapsed pill and expanded panel are both drawn inside it by SwiftUI, so the
/// open/close animation is a single SwiftUI spring with no window-frame animation — which is
/// what kills both the jank and the "desktop flashing through" during the grow.
enum NotchGeometry {

    struct Layout {
        let screen: NSScreen
        let hasNotch: Bool
        let notchWidth: CGFloat
        let notchHeight: CGFloat
        let centerX: CGFloat   // global screen coords
        let topY: CGFloat      // global screen top edge
    }

    static func resolve() -> Layout {
        let screen = NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.main ?? NSScreen.screens[0]
        let inset = screen.safeAreaInsets.top
        let hasNotch = inset > 0
        let l = screen.auxiliaryTopLeftArea ?? .zero
        let r = screen.auxiliaryTopRightArea ?? .zero
        let notchW: CGFloat = (hasNotch && r.minX > l.maxX) ? (r.minX - l.maxX) : 210
        let notchH: CGFloat = hasNotch ? inset : 32
        return Layout(screen: screen,
                      hasNotch: hasNotch,
                      notchWidth: notchW,
                      notchHeight: notchH,
                      centerX: screen.frame.midX,
                      topY: screen.frame.maxY)
    }

    /// The persistent panel-window frame (always the open size).
    static func windowFrame(_ L: Layout, openSize: CGSize) -> NSRect {
        NSRect(x: L.centerX - openSize.width / 2, y: L.topY - openSize.height,
               width: openSize.width, height: openSize.height)
    }

    /// Hover hot-zone while collapsed: notch + widened pill, extended a little downward so
    /// moving up to the notch reliably triggers the expand.
    static func triggerZone(_ L: Layout, sideZone: CGFloat) -> NSRect {
        let w = L.notchWidth + sideZone * 2 + 12
        let h = L.notchHeight + 10
        return NSRect(x: L.centerX - w / 2, y: L.topY - h, width: w, height: h)
    }
}

/// Detected notch dimensions, published so the SwiftUI tree can size the collapsed pill and
/// react to screen-arrangement changes. (User-tunable values live in `AppConfig`.)
@MainActor
final class NotchMetrics: ObservableObject {
    @Published var notchWidth: CGFloat
    @Published var notchHeight: CGFloat

    init(_ L: NotchGeometry.Layout) {
        notchWidth = L.notchWidth
        notchHeight = L.notchHeight
    }

    func update(_ L: NotchGeometry.Layout) {
        notchWidth = L.notchWidth
        notchHeight = L.notchHeight
    }
}
