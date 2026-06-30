import Foundation
import Combine

/// Observable Claude Code usage: identity, lifetime totals (stats-cache), and the live
/// JSONL-derived scan (today / 5h / 7-day / context fill). Heavy work runs off-main.
@MainActor
final class ClaudeUsageStore: ObservableObject {

    @Published private(set) var identity: ClaudeIdentity?
    @Published private(set) var lifetime: ClaudeStatsCache?
    @Published private(set) var scan: ClaudeScanResult?
    /// Real rate limits + context from the statusline bridge (preferred over the proxy/estimate).
    @Published private(set) var statusline: ClaudeStatusLine?
    @Published private(set) var lastUpdated: Date?
    /// True briefly while a manual refresh runs (drives the refresh-button spinner).
    @Published private(set) var isRefreshing = false

    private let scanner = ClaudeJSONLScanner()
    private let workQueue = DispatchQueue(label: "com.personal.notchpilot.claude.scan", qos: .utility)
    private var statsWatcher: FileWatcher?

    func start() {
        refresh()
        let statsURL = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".claude/stats-cache.json")
        statsWatcher = FileWatcher(url: statsURL) { [weak self] in
            self?.refresh()
        }
    }

    /// Manual re-read with a visible spinner (the card's refresh button).
    func manualRefresh() {
        guard !isRefreshing else { return }
        isRefreshing = true
        refresh(manual: true)
    }

    func refresh(manual: Bool = false) {
        workQueue.async { [weak self] in
            guard let self else { return }
            let id = ClaudeIdentity.load()
            let life = ClaudeStatsCache.load()
            let result = self.scanner.scan()
            let sl = ClaudeStatusLine.load()
            DispatchQueue.main.async {
                self.identity = id
                self.lifetime = life
                self.scan = result
                self.statusline = sl
                self.lastUpdated = Date()
                if manual {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { self.isRefreshing = false }
                }
            }
        }
    }

    // MARK: - Derived display values (prefer REAL statusline data, fall back to the proxy)

    /// True when the real 5h/weekly limits from the statusline bridge are fresh enough to show.
    var usesRealLimits: Bool { statusline?.limitsUsable ?? false }
    var limitsAreStale: Bool { statusline != nil && !(statusline?.limitsUsable ?? false) }

    /// 0...1 fill of the 5h window. Real `five_hour.used_percentage` when available, else the
    /// cost-weighted proxy vs an editable budget.
    var fiveHourFill: Double {
        if usesRealLimits, let f = statusline?.fiveHour { return min(1, f.usedPercent / 100) }
        guard let s = scan else { return 0 }
        return min(1, s.weighted5h / max(1, PlanLimits.claudeFiveHourWeighted))
    }
    /// When the 5h window next frees up. Prefers the REAL statusline reset (when fresh AND still in the
    /// future); otherwise ESTIMATES from the always-current JSONL scan — the oldest message in the
    /// rolling 5h window ages out at `oldest5h + 5h`. This survives a stale statusline (the bridge only
    /// updates while a Claude session renders its statusline; left idle it goes stale and its reset
    /// passes → would otherwise blank out). nil only when there's been no Claude activity in the last 5h.
    var fiveHourReset: Date? {
        if usesRealLimits, let d = statusline?.fiveHour?.resetDate, d > Date() { return d }
        if let o = scan?.oldest5h {
            let est = o.addingTimeInterval(5 * 3600)
            return est > Date() ? est : nil
        }
        return nil
    }
    /// True when `fiveHourReset` is the scan-based estimate rather than the real statusline reset.
    var fiveHourResetIsEstimate: Bool {
        !(usesRealLimits && (statusline?.fiveHour?.resetDate.map { $0 > Date() } ?? false))
    }

    /// Real weekly (7-day) window fill, only available from the statusline bridge.
    var weeklyFill: Double? {
        guard usesRealLimits, let w = statusline?.sevenDay else { return nil }
        return min(1, w.usedPercent / 100)
    }
    var weeklyReset: Date? { usesRealLimits ? statusline?.sevenDay?.resetDate : nil }
    var weeklyDisplayFill: Double {
        if let weeklyFill { return weeklyFill }
        guard let scan else { return 0 }
        let weighted = scan.last7Days.reduce(0.0) { $0 + $1.weighted }
        return min(1, weighted / max(1, PlanLimits.claudeWeeklyWeighted))
    }
    var weeklyIsEstimated: Bool { weeklyFill == nil }

    // Context — prefer Claude's own `context_window.used_percentage` (matches the statusline),
    // else the JSONL-reconstructed estimate.
    private var realContext: Bool { statusline?.contextUsable ?? false }
    var contextFill: Double {
        if realContext, let p = statusline?.contextUsedPercent { return min(1, p / 100) }
        return scan?.contextFill ?? 0
    }
    var contextUsed: Int {
        if realContext, let t = statusline?.contextUsedTokens { return t }
        return scan?.contextUsed ?? 0
    }
    var contextWindow: Int {
        if realContext, let w = statusline?.contextWindowSize { return w }
        return scan?.contextWindow ?? 200_000
    }
    var contextModelLabel: String {
        if realContext, let id = statusline?.modelId { return Pricing.shortModel(id) }
        return Pricing.shortModel(scan?.contextModel ?? "—")
    }

    var authed: Bool { identity?.authed ?? false }
}
