import SwiftUI

/// Focused quota dashboard: four rings only, no context-window noise.
struct UsageQuotaDashboardView: View {
    let providers: [ProviderKind]

    @EnvironmentObject var claude: ClaudeUsageStore
    @EnvironmentObject var codex: CodexUsageStore
    @EnvironmentObject var config: AppConfig

    private var items: [QuotaDisplayItem] {
        var result: [QuotaDisplayItem] = []
        if providers.contains(.claude) {
            let locked = !claude.authed   // enabled in settings but no account → greyed + locked
            result.append(QuotaDisplayItem(id: "claude-5h",
                                           provider: "Claude Code",
                                           window: "5h",
                                           fraction: locked ? 0 : claude.fiveHourFill,
                                           tint: Theme.claudeFiveHour,
                                           detail: locked ? L("common.not_logged_in") : resetText(claude.fiveHourReset, fallback: claude.usesRealLimits ? L("usage.window_5h") : L("usage.estimate")),
                                           resetDate: locked ? nil : claude.fiveHourReset,
                                           resetEstimate: !locked && claude.fiveHourResetIsEstimate,
                                           locked: locked, lockBadge: locked))
            result.append(QuotaDisplayItem(id: "claude-weekly",
                                           provider: "Claude Code",
                                           window: L("usage.week"),
                                           fraction: locked ? 0 : claude.weeklyDisplayFill,
                                           tint: Theme.claudeWeekly,
                                           detail: locked ? L("common.not_logged_in") : (claude.weeklyIsEstimated ? L("usage.estimate") : resetText(claude.weeklyReset, fallback: L("usage.window_week"))),
                                           resetDate: locked ? nil : claude.weeklyReset,
                                           locked: locked, lockBadge: false))
        }
        if providers.contains(.codex) {
            let locked = !codex.authed
            result.append(QuotaDisplayItem(id: "codex-5h",
                                           provider: "Codex",
                                           window: "5h",
                                           fraction: locked ? 0 : codex.fiveHourFill,
                                           tint: Theme.codexFiveHour,
                                           detail: locked ? L("common.not_logged_in") : resetText(codex.snapshot?.primary?.resetDate, fallback: L("usage.waiting_session")),
                                           resetDate: locked ? nil : codex.snapshot?.primary?.resetDate,
                                           locked: locked, lockBadge: locked))
            result.append(QuotaDisplayItem(id: "codex-weekly",
                                           provider: "Codex",
                                           window: L("usage.week"),
                                           fraction: locked ? 0 : codex.weeklyFill,
                                           tint: Theme.codexWeekly,
                                           detail: locked ? L("common.not_logged_in") : resetText(codex.snapshot?.secondary?.resetDate, fallback: L("usage.waiting_session")),
                                           resetDate: locked ? nil : codex.snapshot?.secondary?.resetDate,
                                           locked: locked, lockBadge: false))
        }
        return result
    }

    var body: some View {
        HStack(spacing: 10) {
            activityCard
                .frame(width: 238)

            // Right column: 快捷动作 / Automations — chat with Claude to generate a script, save it as a
            // one-tap button. Rings keep showing quota %. (Was games → aquarium → this.) 2026-06-21.
            AutomationsView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var activityCard: some View {
        VStack(spacing: 8) {
            // Codex's two windows ABOVE the ring, Claude's two BELOW — single column, 4 rows total.
            legendColumn(items.filter { $0.id.hasPrefix("codex") })
            ActivityRingStack(items: items)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            legendColumn(items.filter { $0.id.hasPrefix("claude") })
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(Theme.surface.opacity(0.92))
                .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .stroke(Color.white.opacity(0.09), lineWidth: 1))
        )
    }

    private func legendColumn(_ rows: [QuotaDisplayItem]) -> some View {
        VStack(spacing: 5) {
            ForEach(rows) { legendItem($0) }
        }
    }

    private func legendItem(_ item: QuotaDisplayItem) -> some View {
        HStack(spacing: 8) {
            if item.locked {
                Image(systemName: "lock.fill")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(Theme.quiet)
                    .frame(width: 8)
            } else {
                Circle()
                    .fill(item.tint)
                    .frame(width: 8, height: 8)
                    .shadow(color: item.tint.opacity(0.65), radius: 3)
            }
            // Label AND value share ONE font now (was system vs rounded — the "inconsistent font" bug).
            Text(item.shortLabel)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(item.locked ? Theme.quiet : Theme.muted)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Spacer(minLength: 8)
            // Concrete refresh time: "21:30", "21:30+" next-day, "M/d" weekly, "~" estimate, "—" unknown.
            if !item.locked {
                Text(Fmt.resetClock(item.resetDate).map { (item.resetEstimate ? "~" : "") + $0 } ?? "—")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.quiet)
                    .monospacedDigit()
                    .lineLimit(1)
            }
        }
    }

    private func providerCard(title: String, subtitle: String, tint: Color, rows: [QuotaDisplayItem]) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 8) {
                Circle()
                    .fill(tint)
                    .frame(width: 7, height: 7)
                    .shadow(color: tint.opacity(0.55), radius: 4)
                Text(title)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)
                Spacer(minLength: 6)
                Text(subtitle)
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .foregroundStyle(tint)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }

            VStack(spacing: 7) {
                ForEach(rows) { item in
                    quotaBar(item)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Theme.surface.opacity(0.92))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(Color.white.opacity(0.09), lineWidth: 1))
        )
    }

    private func quotaBar(_ item: QuotaDisplayItem) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text(item.window)   // "5h" or the localized weekly label
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Theme.muted)
                    .frame(width: 42, alignment: .leading)
                Text(item.detail)
                    .font(.system(size: 9, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.quiet)
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
                Spacer(minLength: 6)
                Text(Fmt.pct(item.fraction))
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                    .monospacedDigit()
            }
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.09))
                    Capsule()
                        .fill(item.tint)
                        .frame(width: max(5, proxy.size.width * min(1, max(0, item.fraction))))
                        .shadow(color: item.tint.opacity(0.55), radius: 4)
                }
            }
            .frame(height: 6)
        }
    }

    private func resetText(_ date: Date?, fallback: String) -> String {
        guard let date else { return fallback }
        return date > Date() ? L("usage.reset_countdown", Fmt.countdown(to: date)) : L("usage.reset_done")
    }
}

private struct QuotaDisplayItem: Identifiable {
    let id: String
    let provider: String
    let window: String
    let fraction: Double
    let tint: Color
    let detail: String
    var resetDate: Date? = nil     // when this window next refreshes (nil = unknown / proxy / no session)
    var resetEstimate: Bool = false // resetDate is a scan-based estimate (statusline stale) → show "~"
    var locked: Bool = false       // provider enabled but not signed in → greyed, no live arc
    var lockBadge: Bool = false    // draw a single lock glyph on this ring (provider's head ring)

    var shortLabel: String {
        "\(provider.replacingOccurrences(of: " Code", with: "")) \(window)"
    }
}

private struct ActivityRingStack: View {
    let items: [QuotaDisplayItem]
    @State private var displayedFractions: [String: Double] = [:]

    /// Only signed-in providers contribute to the live arcs + the center peak number.
    private var liveItems: [QuotaDisplayItem] { items.filter { !$0.locked } }
    private var peak: QuotaDisplayItem? {
        liveItems.max { $0.fraction < $1.fraction }
    }

    var body: some View {
        let anyLive = !liveItems.isEmpty
        ZStack {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                let size = CGFloat(178 - index * 32)          // wider radial step so rings never touch
                let lineWidth = CGFloat(12)                    // uniform width → a clean black gap between rings
                Circle()
                    .stroke(Color.white.opacity(item.locked ? 0.06 : 0.10), lineWidth: lineWidth)
                    .frame(width: size, height: size)
                if !item.locked {
                    Circle()
                        .trim(from: 0, to: displayedTrim(for: item))
                        .stroke(item.tint, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                        .frame(width: size, height: size)
                        .rotationEffect(.degrees(-90))
                        .shadow(color: item.tint.opacity(0.48), radius: 7)
                }
                // Partial lock (one provider live, the other not) → put a single lock on the locked
                // provider's ring. When NOTHING is connected the center lock says it, so skip these.
                if item.lockBadge && anyLive {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(Theme.muted)
                        .offset(y: -size / 2)
                }
            }

            centerContent
        }
        .frame(width: 196, height: 196)
        .onAppear { animateRings(reset: true) }
        .onChange(of: animationSignature) { _, _ in animateRings(reset: false) }
    }

    @ViewBuilder private var centerContent: some View {
        if liveItems.isEmpty {
            // No provider signed in at all → a lock in the middle instead of a misleading 0%.
            VStack(spacing: 3) {
                Image(systemName: "lock.fill")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(Theme.muted)
                Text(L("common.not_logged_in"))
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(Theme.muted)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
        } else {
            VStack(spacing: 4) {
                Text(Fmt.pct(displayedFraction(for: peak)))
                    .font(.system(size: 34, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                Text(peakLabel)
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(Theme.muted)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
        }
    }

    private var peakLabel: String {
        guard let peak else { return "Quota pressure" }
        return "\(peak.provider.replacingOccurrences(of: " Code", with: "")) \(peak.window)"
    }

    private var animationSignature: String {
        items.map { "\($0.id):\(String(format: "%.4f", min(1, max(0, $0.fraction))))" }.joined(separator: "|")
    }

    private func displayedFraction(for item: QuotaDisplayItem?) -> Double {
        guard let item else { return 0 }
        return displayedFractions[item.id] ?? 0
    }

    private func displayedTrim(for item: QuotaDisplayItem) -> Double {
        let f = min(1, max(0, displayedFraction(for: item)))
        return f <= 0 ? 0 : max(0.012, f)
    }

    private func animateRings(reset: Bool) {
        let targets = items
        if reset || displayedFractions.isEmpty {
            displayedFractions = Dictionary(uniqueKeysWithValues: targets.map { ($0.id, 0) })
        }

        for (index, item) in targets.enumerated() {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08 * Double(index)) {
                withAnimation(.smooth(duration: 0.78 + 0.08 * Double(index))) {
                    displayedFractions[item.id] = min(1, max(0, item.fraction))
                }
            }
        }
    }
}
