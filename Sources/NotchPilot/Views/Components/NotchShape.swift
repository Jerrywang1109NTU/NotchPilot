import SwiftUI

/// The NotchDrop-style silhouette: full-width flush top, **concave (inverse) top corners** that
/// flare outward to blend into the menu bar / physical notch, straight vertical sides, and
/// **convex rounded bottom corners**. (Lakr233/NotchDrop draws this by carving the top corners
/// with a destination-out mask; here it's one explicit Path.)
///
/// Both radii are animatable so the collapsed pill morphs smoothly into the expanded panel
/// (NotchDrop grows the radius 8→32 from closed→open; we interpolate top + bottom together).
struct NotchShape: Shape {
    /// Concave "flare" radius at the top corners (how far the body insets from the full-width top).
    var topCornerRadius: CGFloat = 8
    /// Convex rounded radius at the bottom corners.
    var bottomCornerRadius: CGFloat = 14

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(topCornerRadius, bottomCornerRadius) }
        set { topCornerRadius = newValue.first; bottomCornerRadius = newValue.second }
    }

    func path(in rect: CGRect) -> Path {
        let w = rect.width, h = rect.height
        let t = max(0, min(topCornerRadius, w / 2 - 1, h - 1))
        let b = max(0, min(bottomCornerRadius, (w - 2 * t) / 2, h - t - 0.5))

        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.minY))                          // outer top-left (flush w/ screen)
        // concave top-left flare: from the full-width top edge, curve inward + down to the body side
        p.addQuadCurve(to: CGPoint(x: rect.minX + t, y: rect.minY + t),
                       control: CGPoint(x: rect.minX + t, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.minX + t, y: rect.maxY - b))               // left side (vertical)
        p.addQuadCurve(to: CGPoint(x: rect.minX + t + b, y: rect.maxY),
                       control: CGPoint(x: rect.minX + t, y: rect.maxY))         // convex bottom-left
        p.addLine(to: CGPoint(x: rect.maxX - t - b, y: rect.maxY))              // bottom edge
        p.addQuadCurve(to: CGPoint(x: rect.maxX - t, y: rect.maxY - b),
                       control: CGPoint(x: rect.maxX - t, y: rect.maxY))         // convex bottom-right
        p.addLine(to: CGPoint(x: rect.maxX - t, y: rect.minY + t))              // right side (vertical)
        p.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY),
                       control: CGPoint(x: rect.maxX - t, y: rect.minY))         // concave top-right flare
        p.closeSubpath()                                                         // full-width top edge
        return p
    }
}
