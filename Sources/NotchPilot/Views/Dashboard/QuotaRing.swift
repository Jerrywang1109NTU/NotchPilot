import SwiftUI

/// Circular gauge with threshold color and a center label.
struct QuotaRing: View {
    var fraction: Double            // 0...1
    var label: String               // center big text, e.g. "70%"
    var caption: String? = nil      // center small text, e.g. "5h"
    var size: CGFloat = 92
    var lineWidth: CGFloat = 8
    var tint: Color? = nil          // override threshold color

    private var clamped: Double { min(1, max(0, fraction)) }
    private var color: Color { tint ?? Theme.quota(clamped) }

    var body: some View {
        ZStack {
            Circle().stroke(Color.white.opacity(0.1), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: max(0.004, clamped))
                .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .shadow(color: color.opacity(0.5), radius: 3)
            VStack(spacing: 0) {
                Text(label)
                    .font(.system(size: size * 0.27, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                if let caption {
                    Text(caption)
                        .font(.system(size: size * 0.13, weight: .medium))
                        .foregroundStyle(Theme.muted)
                }
            }
        }
        .frame(width: size, height: size)
        .animation(.spring(response: 0.5, dampingFraction: 0.85), value: clamped)
    }
}
