import SwiftUI

enum Theme {
    static let claude = Color(red: 0.93, green: 0.49, blue: 0.27)   // Anthropic clay
    static let codex  = Color(red: 0.60, green: 0.45, blue: 1.00)   // purple
    static let claudeFiveHour = Color(red: 1.00, green: 0.82, blue: 0.22)
    static let claudeWeekly = Color(red: 1.00, green: 0.42, blue: 0.24)
    static let codexFiveHour = Color(red: 0.72, green: 0.55, blue: 1.00)
    static let codexWeekly = Color(red: 0.48, green: 0.31, blue: 0.95)
    static let panel  = Color(red: 0.025, green: 0.025, blue: 0.025)
    static let surface = Color(red: 0.075, green: 0.075, blue: 0.075)
    static let surfaceRaised = Color(red: 0.105, green: 0.105, blue: 0.105)
    static let card = surface
    static let cardStroke = Color.white.opacity(0.10)
    static let hairline = Color.white.opacity(0.11)
    static let muted = Color.white.opacity(0.55)
    static let quiet = Color.white.opacity(0.34)

    static func quota(_ f: Double) -> Color {
        if f < 0.6 { return Color(red: 0.30, green: 0.82, blue: 0.45) }   // green
        if f < 0.85 { return Color(red: 0.98, green: 0.74, blue: 0.20) }  // amber
        return Color(red: 0.96, green: 0.36, blue: 0.34)                  // red
    }
}

/// Rounded card surface.
struct Card<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        content
            .padding(12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Theme.card)
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(Theme.cardStroke, lineWidth: 1))
            )
    }
}

struct PlanBadge: View {
    let text: String
    var tint: Color = .white
    var body: some View {
        Text(text)
            .font(.system(size: 9, weight: .semibold, design: .rounded))
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(Capsule().fill(tint.opacity(0.14)))
            .overlay(Capsule().stroke(tint.opacity(0.28), lineWidth: 0.5))
            .foregroundStyle(tint)
    }
}

struct AuthDot: View {
    let ok: Bool
    var body: some View {
        Circle()
            .fill(ok ? Color(red: 0.30, green: 0.82, blue: 0.45) : Color.gray)
            .frame(width: 6, height: 6)
    }
}

/// Thin labelled progress bar (used for context fill).
struct LabeledBar: View {
    var fraction: Double
    var tint: Color
    var leading: String
    var trailing: String
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 8) {
                Text(leading)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(Theme.muted)
                    .lineLimit(1)
                Spacer()
                Text(trailing)
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.88))
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)
            }
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.09))
                    Capsule().fill(tint)
                        .frame(width: max(3, g.size.width * min(1, max(0, fraction))))
                }
            }
            .frame(height: 5)
        }
    }
}

struct StatLine: View {
    let label: String
    let value: String
    var valueColor: Color = .white
    var body: some View {
        HStack(spacing: 8) {
            Text(label)
                .font(.system(size: 10))
                .foregroundStyle(Theme.muted)
                .lineLimit(1)
            Spacer()
            Text(value)
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .foregroundStyle(valueColor)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
    }
}

struct IconOnlyButton: View {
    let systemName: String
    var tint: Color = .white
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(tint.opacity(0.9))
                .frame(width: 22, height: 22)
                .background(Circle().fill(Color.white.opacity(0.055)))
                .overlay(Circle().stroke(Color.white.opacity(0.08), lineWidth: 0.5))
        }
        .buttonStyle(.plain)
    }
}

struct MetricReadout: View {
    let label: String
    let value: String
    var tint: Color = .white
    var align: HorizontalAlignment = .leading

    var body: some View {
        VStack(alignment: align, spacing: 2) {
            Text(label)
                .font(.system(size: 9, weight: .medium))
                .foregroundStyle(Theme.quiet)
                .lineLimit(1)
            Text(value)
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .foregroundStyle(tint)
                .lineLimit(1)
                .minimumScaleFactor(0.72)
        }
    }
}

struct ThinDivider: View {
    var body: some View {
        Rectangle()
            .fill(Theme.hairline)
            .frame(height: 1)
    }
}
