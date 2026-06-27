import SwiftUI

/// Compact spectrum bars for the collapsed pill. PURELY stylized (no audio capture) so it costs
/// almost nothing and never needs Screen-Recording permission — the pill animates whenever music
/// plays. Album-color tinted. (The real captured spectrum lives only in the open media tab.)
struct WaveformBars: View {
    var playing: Bool
    var color: Color = .white
    var bars: Int = 4
    var maxHeight: CGFloat = 13
    var barWidth: CGFloat = 2.5
    var spacing: CGFloat = 2

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !playing)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            HStack(alignment: .center, spacing: spacing) {
                ForEach(0..<bars, id: \.self) { i in
                    let v = playing ? SpectrumLevels.synthetic(i, bars: bars, t: t) : 0
                    Capsule()
                        .fill(color.opacity(playing ? 0.95 : 0.3))
                        .frame(width: barWidth, height: 3 + CGFloat(v) * (maxHeight - 3))
                }
            }
        }
        .frame(height: maxHeight)
    }
}

enum SpectrumLevels {
    /// Lively spectrum-shaped animation: a low-mid-weighted arch, bars bobbing at varied rates.
    static func synthetic(_ i: Int, bars: Int, t: Double) -> Double {
        let x = Double(i) / Double(max(bars - 1, 1))
        let arch = 0.45 + 0.55 * sin((x * 0.85 + 0.08) * .pi)      // fuller toward the low-mids
        let speed = 5.0 + Double(i % 4) * 1.7
        let osc = 0.5 + 0.5 * sin(t * speed + Double(i) * 0.9)
        let wob = 0.12 * sin(t * 1.7 + Double(i) * 0.5)
        return min(1, max(0.06, arch * (0.45 + 0.55 * osc) + wob))
    }
}
