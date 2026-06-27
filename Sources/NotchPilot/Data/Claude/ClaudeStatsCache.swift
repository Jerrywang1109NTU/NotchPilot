import Foundation

/// Loader for ~/.claude/stats-cache.json. This file is a periodically-recomputed cache
/// (often days stale), so we use it only for lifetime totals shown with an "as of" date.
struct ClaudeStatsCache: Codable {

    struct ModelUsage: Codable {
        let inputTokens: Int
        let outputTokens: Int
        let cacheReadInputTokens: Int
        let cacheCreationInputTokens: Int
        let costUSD: Double?
    }

    let totalSessions: Int
    let totalMessages: Int
    let firstSessionDate: String?
    let lastComputedDate: String?
    let modelUsage: [String: ModelUsage]

    static func load() -> ClaudeStatsCache? {
        let u = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".claude/stats-cache.json")
        guard let data = try? Data(contentsOf: u) else { return nil }
        return try? JSONDecoder().decode(ClaudeStatsCache.self, from: data)
    }

    var lifetimeTokens: Int {
        modelUsage.values.reduce(0) {
            $0 + $1.inputTokens + $1.outputTokens + $1.cacheReadInputTokens + $1.cacheCreationInputTokens
        }
    }

    /// Lifetime API-equivalent cost computed from our price table (costUSD is 0 on Max).
    var lifetimeCostEquivalent: Double {
        modelUsage.reduce(0.0) { acc, kv in
            acc + Pricing.anthropicCost(model: kv.key,
                                        input: kv.value.inputTokens,
                                        output: kv.value.outputTokens,
                                        cacheWrite: kv.value.cacheCreationInputTokens,
                                        cacheRead: kv.value.cacheReadInputTokens)
        }
    }

    var asOfDate: Date? {
        guard let s = lastComputedDate else { return nil }
        // lastComputedDate may be "2026-06-03" or an ISO timestamp.
        if let d = ISO8601DateFormatter().date(from: s) { return d }
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"
        return f.date(from: s)
    }
}
