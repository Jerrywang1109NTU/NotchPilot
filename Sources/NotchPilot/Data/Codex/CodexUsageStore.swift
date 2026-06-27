import Foundation
import Combine

/// Observable Codex usage. The newest rollout's last `token_count` event gives live
/// 5h + weekly rate-limit percentages with REAL reset epochs, plus session token totals.
@MainActor
final class CodexUsageStore: ObservableObject {

    @Published private(set) var auth: CodexAuth?
    @Published private(set) var snapshot: CodexSnapshot?
    @Published private(set) var lastUpdated: Date?
    /// True briefly while a manual refresh runs (drives the refresh-button spinner).
    @Published private(set) var isRefreshing = false

    private let workQueue = DispatchQueue(label: "com.personal.notchpilot.codex.scan", qos: .utility)
    private var sessionsWatcher: FileWatcher?

    func start() {
        refresh()
        let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex/sessions")
        sessionsWatcher = FileWatcher(url: dir) { [weak self] in
            self?.refresh()
        }
    }

    /// Manual re-read of auth.json + the newest rollout, with a visible spinner. Use this for
    /// the card's refresh button (e.g. after re-running `codex login`).
    func manualRefresh() {
        guard !isRefreshing else { return }
        isRefreshing = true
        refresh(manual: true)
    }

    func refresh(manual: Bool = false) {
        workQueue.async { [weak self] in
            guard let self else { return }
            let auth = CodexAuth.load()
            let snap = CodexRolloutParser.latestSnapshot()
            DispatchQueue.main.async {
                self.auth = auth
                if let snap { self.snapshot = snap }
                self.lastUpdated = Date()
                if manual {
                    // keep the spinner visible long enough to read as a deliberate action
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { self.isRefreshing = false }
                }
            }
        }
    }

    var authed: Bool { auth?.authed ?? false }

    var fiveHourFill: Double { fill(snapshot?.primary) }
    var weeklyFill: Double { fill(snapshot?.secondary) }

    /// 0...1 fill for a rate window. A window whose reset time has already PASSED has rolled over,
    /// so its stale rollout percent no longer applies → treat it as 0 until a fresh Codex session
    /// writes a new `token_count` event. (Fixes the "已重置 86%" contradiction.)
    private func fill(_ w: CodexRateWindow?) -> Double {
        guard let w else { return 0 }
        if w.resetDate <= Date() { return 0 }
        return min(1, max(0, w.usedPercent / 100))
    }

    /// Worst-case usage across both windows, for the collapsed-pill dot color.
    var worstUsedPercent: Double {
        max(fiveHourFill, weeklyFill) * 100
    }
}
