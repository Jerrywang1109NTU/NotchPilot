import SwiftUI

struct ClaudeUsageCard: View {
    @EnvironmentObject var store: ClaudeUsageStore
    @EnvironmentObject var config: AppConfig

    private var accent: Color { config.accent(.claude) }

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 10) {
                header

                if let scan = store.scan {
                    hero(scan)
                    rateBars(scan)
                    LabeledBar(fraction: store.contextFill,
                               tint: accent,
                               leading: L("usage.context_model", store.contextModelLabel),
                               trailing: "\(Fmt.tokens(store.contextUsed))/\(Fmt.tokens(store.contextWindow))")
                    ThinDivider()
                    footer(scan)
                } else {
                    loading
                }
            }
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Claude")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                Text(identityLine)
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(Theme.quiet)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer(minLength: 6)
            IconOnlyButton(systemName: "arrow.clockwise", tint: store.isRefreshing ? accent : .white) {
                store.manualRefresh()
            }
            AuthDot(ok: store.authed)
            PlanBadge(text: store.identity?.planLabel ?? "—", tint: accent)
        }
    }

    private var identityLine: String {
        store.identity?.email ?? L("common.not_logged_in")
    }

    private func hero(_ scan: ClaudeScanResult) -> some View {
        HStack(alignment: .bottom, spacing: 10) {
            VStack(alignment: .leading, spacing: 0) {
                Text(Fmt.pct(store.fiveHourFill))
                    .font(.system(size: 44, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                Text(store.usesRealLimits ? L("usage.quota_5h") : L("usage.estimate_5h"))
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(Theme.muted)
            }
            Spacer(minLength: 4)
            VStack(alignment: .trailing, spacing: 8) {
                    MetricReadout(label: L("usage.today"), value: Fmt.tokens(scan.todayTotal), tint: .white, align: .trailing)
                    MetricReadout(label: L("usage.context"), value: Fmt.pct(store.contextFill), tint: accent, align: .trailing)
                if !store.usesRealLimits, let seconds = scan.headroomSeconds() {
                    MetricReadout(label: L("usage.release"), value: Fmt.remaining(seconds), tint: Theme.muted, align: .trailing)
                }
            }
        }
        .frame(height: 98, alignment: .bottom)
    }

    private func footer(_ scan: ClaudeScanResult) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 10) {
                MetricReadout(label: L("usage.api_equiv"), value: Fmt.usd(scan.todayCost), tint: accent)
                Spacer()
                if let lifetime = store.lifetime {
                    MetricReadout(label: L("usage.lifetime"), value: Fmt.tokens(lifetime.lifetimeTokens), tint: Theme.muted, align: .trailing)
                }
            }
            MiniBars(values: scan.last7Days.map { Double($0.tokens) },
                     labels: scan.last7Days.map { Fmt.weekdayLetter($0.date) },
                     tint: accent,
                     height: 36)
        }
    }

    private var loading: some View {
        VStack {
            Spacer()
            ProgressView().controlSize(.small)
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }

    /// Real 5h + weekly windows (from the statusline bridge, matching the user's statusline),
    /// or the editable cost-weighted proxy budget as a fallback when no real data is available.
    @ViewBuilder private func rateBars(_ scan: ClaudeScanResult) -> some View {
        if store.usesRealLimits {
            LabeledBar(fraction: store.fiveHourFill,
                       tint: Theme.quota(store.fiveHourFill),
                       leading: L("usage.quota_5h"),
                       trailing: resetText(store.fiveHourReset))
            if let weekly = store.weeklyFill {
                LabeledBar(fraction: weekly,
                           tint: Theme.quota(weekly),
                           leading: L("usage.quota_week"),
                           trailing: resetText(store.weeklyReset))
            }
        } else {
            LabeledBar(fraction: store.fiveHourFill,
                       tint: Theme.quota(store.fiveHourFill),
                       leading: L("usage.budget_5h_est"),
                       trailing: "\(Fmt.tokens(scan.weighted5h))/\(Fmt.tokens(config.data.claudeFiveHourBudget))")
        }
    }

    private func resetText(_ date: Date?) -> String {
        guard let date else { return "—" }
        return date > Date() ? L("usage.reset_countdown", Fmt.countdown(to: date)) : L("usage.reset_done")
    }
}
