import SwiftUI

/// A single line of text that auto-scrolls (marquee) ONLY when it overflows its width — otherwise it
/// sits static, tail-truncated. NotchNook-style cadence: hold at the start, glide left at a calm
/// constant speed, hold at the end, snap back, repeat. Soft fade masks dissolve both edges instead of
/// hard-clipping. Driven by `TimelineView(.animation)` (same as the pill waveform) so there's no
/// per-frame `Timer`/state; only animates while it's on screen (the hover reveal). Respects Reduce
/// Motion (static + truncated).
struct MarqueeText: View {
    let text: String
    var font: Font = .system(size: 12, weight: .medium)
    var color: Color = .white
    var centered: Bool = false         // center when the text FITS (long text still scrolls from the left)
    var speed: CGFloat = 32            // points / second — slow & readable
    var startPause: Double = 1.1       // hold before each pass
    var endPause: Double = 1.1         // hold at the end before snapping back
    var fade: CGFloat = 10             // edge fade width in points
    var tailGap: CGFloat = 16          // extra travel past the last glyph so it fully clears

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var textWidth: CGFloat = 0
    @State private var containerWidth: CGFloat = 0

    private var overflow: CGFloat { max(0, textWidth - containerWidth) }
    private var scrolls: Bool { overflow > 0.5 && !reduceMotion }
    private var distance: CGFloat { overflow + tailGap }

    /// Sawtooth-with-pauses offset for time `t` (seconds): 0 → hold → linear glide to −distance → hold → repeat.
    private func offset(at t: Double) -> CGFloat {
        let travel = Double(distance / max(1, speed))
        let period = startPause + travel + endPause
        let phase = t.truncatingRemainder(dividingBy: period)
        if phase < startPause { return 0 }
        if phase < startPause + travel { return -distance * CGFloat((phase - startPause) / travel) }
        return -distance
    }

    private var fitAlign: Alignment { centered ? .center : .leading }

    var body: some View {
        ZStack(alignment: scrolls ? .leading : fitAlign) {
            if scrolls {
                TimelineView(.animation) { ctx in
                    Text(text).font(font).foregroundStyle(color).lineLimit(1).fixedSize()
                        .offset(x: offset(at: ctx.date.timeIntervalSinceReferenceDate))
                }
            } else {
                Text(text).font(font).foregroundStyle(color).lineLimit(1).truncationMode(.tail)
            }
        }
        .frame(maxWidth: .infinity, alignment: scrolls ? .leading : fitAlign)
        .background(GeometryReader { g in
            Color.clear
                .onAppear { containerWidth = g.size.width }
                .onChange(of: g.size.width) { _, w in containerWidth = w }
        })
        // Hidden probe measures the true (untruncated) text width.
        .background(
            Text(text).font(font).lineLimit(1).fixedSize().hidden()
                .background(GeometryReader { g in
                    Color.clear
                        .onAppear { textWidth = g.size.width }
                        .onChange(of: g.size.width) { _, w in textWidth = w }
                })
        )
        .clipped()
        .mask(scrolls ? AnyView(fadeMask) : AnyView(Rectangle()))
        .animation(.easeInOut(duration: 0.2), value: scrolls)
    }

    private var fadeMask: some View {
        GeometryReader { g in
            let w = max(g.size.width, 1)
            let f = min(0.45, fade / w)
            LinearGradient(stops: [
                .init(color: .clear, location: 0),
                .init(color: .black, location: f),
                .init(color: .black, location: 1 - f),
                .init(color: .clear, location: 1),
            ], startPoint: .leading, endPoint: .trailing)
        }
    }
}
