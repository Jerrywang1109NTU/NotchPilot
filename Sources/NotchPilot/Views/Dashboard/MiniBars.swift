import SwiftUI

/// Compact 7-day bar chart. The last bar (today) is highlighted.
struct MiniBars: View {
    let values: [Double]
    let labels: [String]
    var tint: Color
    var height: CGFloat = 40

    var body: some View {
        let maxV = max(values.max() ?? 1, 1)
        HStack(alignment: .bottom, spacing: 4) {
            ForEach(Array(values.enumerated()), id: \.offset) { i, v in
                VStack(spacing: 3) {
                    Spacer(minLength: 0)
                    RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                        .fill(tint.opacity(i == values.count - 1 ? 1.0 : 0.45))
                        .frame(height: max(2, CGFloat(v / maxV) * (height - 12)))
                    Text(labels[safe: i] ?? "")
                        .font(.system(size: 7))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .frame(height: height)
    }
}

extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}
