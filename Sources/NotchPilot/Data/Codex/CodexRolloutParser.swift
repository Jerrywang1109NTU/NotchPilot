import Foundation

struct CodexTokenUsage {
    var input = 0
    var cachedInput = 0
    var output = 0
    var reasoning = 0
    var total = 0
}

struct CodexRateWindow {
    let usedPercent: Double
    let windowMinutes: Int
    let resetsAt: Double   // Unix seconds

    var resetDate: Date { Date(timeIntervalSince1970: resetsAt) }
    /// "5h" / "weekly" label from the window length.
    var label: String {
        switch windowMinutes {
        case 0..<120: return "\(windowMinutes)m"
        case 120..<1440: return "\(windowMinutes / 60)h"
        case 1440: return "daily"
        case 10080: return "weekly"
        default: return "\(windowMinutes / 60)h"
        }
    }
}

struct CodexSnapshot {
    var total = CodexTokenUsage()
    var last = CodexTokenUsage()
    var contextWindow: Int?
    var primary: CodexRateWindow?      // 5h window
    var secondary: CodexRateWindow?    // weekly window
    var plan: String?
    var sessionModified: Date?

    var modelName: String { CodexRolloutParser.modelName(forContextWindow: contextWindow) }

    /// How full the model context is right now (last turn's input vs window).
    var contextFill: Double {
        guard let w = contextWindow, w > 0 else { return 0 }
        let used = last.input > 0 ? last.input : total.input
        return min(1, Double(used) / Double(w))
    }
    var contextUsed: Int { last.input > 0 ? last.input : total.input }
}

/// Finds the newest ~/.codex/sessions/**/rollout-*.jsonl and reads the LAST token_count event.
/// rate_limits live inside `payload` (sibling of `info`); resets_at are Unix seconds.
enum CodexRolloutParser {

    private static var sessionsDir: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex/sessions")
    }

    static func newestRollout() -> URL? { recentRollouts(limit: 1).first }

    /// The most recent rollout files by mtime (newest first), capped — used to look past brand-new
    /// EMPTY sessions (e.g. a `codex` launched but never run) that carry no `token_count`/`rate_limits`.
    private static func recentRollouts(limit: Int) -> [URL] {
        guard let en = FileManager.default.enumerator(
            at: sessionsDir,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles]) else { return [] }
        var all: [(URL, Date)] = []
        for case let u as URL in en
            where u.lastPathComponent.hasPrefix("rollout-") && u.pathExtension == "jsonl" {
            let m = (try? u.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
            all.append((u, m))
        }
        return all.sorted { $0.1 > $1.1 }.prefix(limit).map { $0.0 }
    }

    /// Newest usable snapshot. Walks recent rollouts newest-first and returns the first one carrying
    /// rate-limit data; if none of the recent files have rate limits, falls back to the newest one with
    /// any `token_count` (usage totals only). This way a fresh empty session no longer blanks the rings.
    static func latestSnapshot() -> CodexSnapshot? {
        var firstWithToken: CodexSnapshot?
        for url in recentRollouts(limit: 12) {
            guard let s = snapshot(from: url) else { continue }
            if firstWithToken == nil { firstWithToken = s }
            if s.primary != nil || s.secondary != nil { return s }   // prefer one with real rate limits
        }
        return firstWithToken
    }

    /// Parse one rollout file → the snapshot from its LAST `token_count` event (nil if it has none).
    private static func snapshot(from url: URL) -> CodexSnapshot? {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        let mtime = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate

        var snap: CodexSnapshot?
        text.enumerateLines { line, _ in
            guard line.contains("token_count") else { return }
            guard let data = line.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let payload = obj["payload"] as? [String: Any],
                  (payload["type"] as? String) == "token_count" else { return }

            var s = CodexSnapshot()
            s.sessionModified = mtime

            if let info = payload["info"] as? [String: Any] {
                if let t = info["total_token_usage"] as? [String: Any] { s.total = usage(t) }
                if let l = info["last_token_usage"] as? [String: Any] { s.last = usage(l) }
                s.contextWindow = info["model_context_window"] as? Int
            }
            if let rl = payload["rate_limits"] as? [String: Any] {
                s.primary = window(rl["primary"])
                s.secondary = window(rl["secondary"])
                s.plan = rl["plan_type"] as? String
            }
            snap = s   // last token_count wins
        }
        return snap
    }

    private static func usage(_ d: [String: Any]) -> CodexTokenUsage {
        CodexTokenUsage(
            input: (d["input_tokens"] as? Int) ?? 0,
            cachedInput: (d["cached_input_tokens"] as? Int) ?? 0,
            output: (d["output_tokens"] as? Int) ?? 0,
            reasoning: (d["reasoning_output_tokens"] as? Int) ?? 0,
            total: (d["total_tokens"] as? Int) ?? 0)
    }

    private static func window(_ any: Any?) -> CodexRateWindow? {
        guard let d = any as? [String: Any],
              let used = d["used_percent"] as? Double,
              let mins = d["window_minutes"] as? Int,
              let reset = d["resets_at"] as? Double else { return nil }
        return CodexRateWindow(usedPercent: used, windowMinutes: mins, resetsAt: reset)
    }

    static func modelName(forContextWindow w: Int?) -> String {
        switch w {
        case 258_400, 272_000: return "GPT-5 Codex"
        case 400_000: return "GPT-5"
        default: return "Codex"
        }
    }
}
