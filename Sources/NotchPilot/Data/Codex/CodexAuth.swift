import Foundation

/// Auth state read from ~/.codex/auth.json.
struct CodexAuth {
    let mode: String          // "ChatGPT" / "API key" / "—"
    let usesApiKey: Bool
    let authed: Bool
    let accountId: String?
    let lastRefresh: Date?

    static func load() -> CodexAuth {
        let u = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex/auth.json")
        guard let data = try? Data(contentsOf: u),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return CodexAuth(mode: "—", usesApiKey: false, authed: false, accountId: nil, lastRefresh: nil)
        }
        let rawMode = (root["auth_mode"] as? String)?.lowercased() ?? ""
        let apiKey = root["OPENAI_API_KEY"] as? String
        let usesApiKey = !(apiKey ?? "").isEmpty
        let tokens = root["tokens"] as? [String: Any]
        let accountId = tokens?["account_id"] as? String

        var refresh: Date?
        if let s = root["last_refresh"] as? String {
            refresh = ISO8601DateFormatter().date(from: s)
        }

        let modeLabel: String
        if usesApiKey { modeLabel = "API key" }
        else if rawMode.contains("chatgpt") { modeLabel = "ChatGPT" }
        else if !rawMode.isEmpty { modeLabel = rawMode.capitalized }
        else { modeLabel = "—" }

        return CodexAuth(mode: modeLabel,
                         usesApiKey: usesApiKey,
                         authed: usesApiKey || tokens != nil,
                         accountId: accountId,
                         lastRefresh: refresh)
    }
}
