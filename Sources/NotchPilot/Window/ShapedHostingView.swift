import AppKit
import SwiftUI

/// NSHostingView whose interactive region is clamped to the visible NotchShape silhouette while
/// the panel is open. AppKit hit-testing is rectangular, so without this the transparent corners
/// and side margins of the (always open-sized) window would swallow clicks instead of passing
/// them through to whatever is behind. `silhouette` returns the visible panel size + shape, or
/// nil when the whole view should be click-through (collapsed).
final class ShapedHostingView<V: View>: NSHostingView<V> {

    /// Provides the current interactive silhouette, or nil for full pass-through.
    var silhouette: (() -> (size: CGSize, shape: NotchShape)?)?

    /// The panel is a non-activating panel, so without this the FIRST click after it opens
    /// (especially on cold start, when the app isn't active) is swallowed just to focus the
    /// window — leaving tab/buttons unresponsive until a second click. Accept it directly.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let provider = silhouette, let s = provider() else { return nil }
        let local = convert(point, from: superview)   // point in this view's coordinate space

        // The panel is drawn top-aligned and horizontally centered (see NotchRootView). The "top"
        // of the view depends on whether the hosting view is flipped.
        let originY = isFlipped ? 0 : bounds.height - s.size.height
        let rect = CGRect(x: (bounds.width - s.size.width) / 2, y: originY,
                          width: s.size.width, height: s.size.height)
        guard rect.contains(local) else { return nil }

        // NotchShape is authored in top-left coordinates; map the local point into it.
        let inShape = CGPoint(
            x: local.x - rect.minX,
            y: isFlipped ? local.y - rect.minY : rect.maxY - local.y)
        guard s.shape.path(in: CGRect(origin: .zero, size: s.size)).contains(inShape) else { return nil }
        return super.hitTest(point)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    required init(rootView: V) { super.init(rootView: rootView) }
}
