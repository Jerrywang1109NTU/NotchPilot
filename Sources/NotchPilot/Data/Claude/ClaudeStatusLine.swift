import Foundation

/// Claude's REAL rate limits + context window. Claude only exposes these via the statusline
/// command's stdin (not on disk), so `~/.claude/statusline-command.sh` persists that payload to
/// `~/.claude/notchpilot/statusline.json` on each render and we read it here. This makes the
/// Claude card match the user's statusline exactly, instead of the cost-weighted proxy.
///
/// Schema (observed): `rate_limits.{five_hour,seven_day}.{used_percentage,resets_at}`,
/// `context_window.{used_percentage,context_window_size,current_usage{...}}`, `model.{id,display_name}`.
struct ClaudeStatusLine {

    struct Window {
        let usedPercent: Double      // 0...100
        let resetsAt: Double?        // unix seconds
        var resetDate: Date? { resetsAt.map { Date(timeIntervalSince1970: $0) } }
    }

    var fiveHour: Window?
    var sevenDay: Window?
    var contextUsedPercent: Double?  // 0...100
    var contextWindowSize: Int?
    var contextUsedTokens: Int?
    var modelId: String?
    var modelDisplay: String?
    var sessionId: String?
    var modified: Date?

    /// The file refreshes only while a Claude session renders its statusline. Rate limits are
    /// account-global + slow-changing, so they stay usable for a while; context is per-session and
    /// changes every turn, so it needs to be fresh.
    var ageSeconds: Double { modified.map { Date().timeIntervalSince($0) } ?? .infinity }
    var limitsUsable: Bool { fiveHour != nil && ageSeconds < 3600 }     // 1h
    var contextUsable: Bool { contextUsedPercent != nil && ageSeconds < 900 } // 15m

    static func load() -> ClaudeStatusLine? {
        let u = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".claude/notchpilot/statusline.json")
        guard let data = try? Data(contentsOf: u),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }

        var sl = ClaudeStatusLine()
        if let rl = root["rate_limits"] as? [String: Any] {
            sl.fiveHour = window(rl["five_hour"])
            sl.sevenDay = window(rl["seven_day"])
        }
        if let cw = root["context_window"] as? [String: Any] {
            sl.contextUsedPercent = num(cw["used_percentage"])
            sl.contextWindowSize = int(cw["context_window_size"])
            if let cu = cw["current_usage"] as? [String: Any] {
                sl.contextUsedTokens = int(cu["input_tokens"]) + int(cu["cache_creation_input_tokens"]) + int(cu["cache_read_input_tokens"])
            } else {
                let ti = int(cw["total_input_tokens"]); if ti > 0 { sl.contextUsedTokens = ti }
            }
        }
        if let m = root["model"] as? [String: Any] {
            sl.modelId = m["id"] as? String
            sl.modelDisplay = m["display_name"] as? String
        }
        sl.sessionId = root["session_id"] as? String
        sl.modified = (try? u.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate

        // Require at least one real signal, else treat as absent (fall back to the proxy).
        return (sl.fiveHour != nil || sl.contextUsedPercent != nil) ? sl : nil
    }

    private static func window(_ any: Any?) -> Window? {
        guard let d = any as? [String: Any], let p = num(d["used_percentage"]) else { return nil }
        return Window(usedPercent: p, resetsAt: num(d["resets_at"]))
    }
    private static func num(_ v: Any?) -> Double? { (v as? NSNumber)?.doubleValue }
    private static func int(_ v: Any?) -> Int { (v as? NSNumber)?.intValue ?? 0 }
}
