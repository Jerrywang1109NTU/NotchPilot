import SwiftUI

struct CodexUsageCard: View {
    @EnvironmentObject var store: CodexUsageStore
    @EnvironmentObject var config: AppConfig

    private var accent: Color { config.accent(.codex) }
    private var cfg: ProviderConfig { config.data.codex }

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 10) {
                header

                if let snapshot = store.snapshot {
                    hero(snapshot)
                    LabeledBar(fraction: percent(snapshot.primary),
                               tint: Theme.quota(percent(snapshot.primary)),
                               leading: L("usage.window_5h"),
                               trailing: resetText(snapshot.primary))
                    LabeledBar(fraction: percent(snapshot.secondary),
                               tint: Theme.quota(percent(snapshot.secondary)),
                               leading: L("usage.window_week"),
                               trailing: resetText(snapshot.secondary))
                    LabeledBar(fraction: effectiveFill(snapshot),
                               tint: accent,
                               leading: L("usage.context_model", modelLabel),
                               trailing: "\(Fmt.tokens(snapshot.contextUsed))/\(Fmt.tokens(effectiveWindow(snapshot)))")
                    ThinDivider()
                    footer(snapshot)
                } else {
                    empty
                }
            }
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Codex")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                Text(accountLine)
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
            PlanBadge(text: (store.snapshot?.plan ?? store.auth?.mode ?? "—").capitalized, tint: accent)
        }
    }

    private var accountLine: String {
        guard store.authed else { return L("common.not_logged_in") }
        guard let id = store.auth?.accountId, !id.isEmpty else { return store.auth?.mode ?? L("common.logged_in") }
        return L("usage.account", String(id.prefix(8)))
    }

    private var modelLabel: String {
        if !cfg.modelOverride.isEmpty { return cfg.modelOverride }
        return store.snapshot?.modelName ?? "session"
    }

    private func hero(_ snapshot: CodexSnapshot) -> some View {
        HStack(alignment: .bottom, spacing: 10) {
            VStack(alignment: .leading, spacing: 0) {
                Text(Fmt.pctRaw(snapshot.primary?.usedPercent ?? 0))
                    .font(.system(size: 44, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                Text(L("usage.quota_5h"))
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(Theme.muted)
            }
            Spacer(minLength: 4)
            VStack(alignment: .trailing, spacing: 8) {
                MetricReadout(label: L("usage.week"), value: Fmt.pctRaw(snapshot.secondary?.usedPercent ?? 0), tint: accent, align: .trailing)
                MetricReadout(label: L("usage.context"), value: Fmt.pct(effectiveFill(snapshot)), tint: accent, align: .trailing)
                MetricReadout(label: L("usage.session"), value: Fmt.tokens(snapshot.total.total), tint: .white, align: .trailing)
            }
        }
        .frame(height: 98, alignment: .bottom)
    }

    private func footer(_ snapshot: CodexSnapshot) -> some View {
        HStack(spacing: 10) {
            MetricReadout(label: L("usage.output"), value: Fmt.tokens(snapshot.total.output), tint: .white)
            MetricReadout(label: L("usage.reasoning"), value: Fmt.tokens(snapshot.total.reasoning), tint: accent)
            Spacer()
            if let modified = snapshot.sessionModified, Date().timeIntervalSince(modified) > 3600 {
                Text(L("usage.expired", Fmt.asOf(modified)))
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(Theme.quota(1.0))
                    .lineLimit(1)
            } else if let updated = store.lastUpdated {
                Text(L("usage.updated", Fmt.asOf(updated)))
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(Theme.quiet)
                    .lineLimit(1)
            }
        }
    }

    private var empty: some View {
        VStack(spacing: 7) {
            Spacer()
            Text(store.authed ? L("usage.no_codex_session") : L("usage.codex_not_logged_in"))
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white)
            Text(store.authed ? L("usage.run_codex_hint") : L("usage.cli_login_hint"))
                .font(.system(size: 10))
                .foregroundStyle(Theme.muted)
                .lineLimit(1)
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }

    private func effectiveWindow(_ snapshot: CodexSnapshot) -> Int {
        cfg.contextWindowOverride > 0 ? cfg.contextWindowOverride : (snapshot.contextWindow ?? 0)
    }

    private func effectiveFill(_ snapshot: CodexSnapshot) -> Double {
        let window = effectiveWindow(snapshot)
        return window > 0 ? min(1, Double(snapshot.contextUsed) / Double(window)) : 0
    }

    private func percent(_ window: CodexRateWindow?) -> Double {
        (window?.usedPercent ?? 0) / 100
    }

    private func resetText(_ window: CodexRateWindow?) -> String {
        guard let window else { return "—" }
        let reset = window.resetDate
        return reset > Date() ? L("usage.reset_countdown", Fmt.countdown(to: reset)) : L("usage.window_passed")
    }
}
