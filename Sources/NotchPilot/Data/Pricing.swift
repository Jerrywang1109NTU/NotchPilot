import Foundation

/// USD-per-1M-token price tables (approximate, 2026) and per-model context windows.
/// Cost on a Max/Plus subscription is NOT money you pay — it's shown as an
/// "API-equivalent" reference only.
enum Pricing {

    struct Rate {
        let input: Double      // USD / 1M
        let output: Double
        let cacheWrite: Double // cache_creation (5m)
        let cacheRead: Double
    }

    /// Anthropic pricing by model family (matched loosely on the model id).
    static func anthropic(_ model: String) -> Rate {
        let m = model.lowercased()
        if m.contains("opus") {
            return Rate(input: 15, output: 75, cacheWrite: 18.75, cacheRead: 1.5)
        } else if m.contains("haiku") {
            return Rate(input: 1, output: 5, cacheWrite: 1.25, cacheRead: 0.1)
        } else { // sonnet / default
            return Rate(input: 3, output: 15, cacheWrite: 3.75, cacheRead: 0.3)
        }
    }

    /// OpenAI/Codex pricing (GPT-5 family, approximate) for an API-equivalent reference.
    static func openAI(_ model: String) -> Rate {
        // Codex on ChatGPT plans is subscription-based; these are reference API prices.
        return Rate(input: 1.25, output: 10, cacheWrite: 1.25, cacheRead: 0.125)
    }

    /// Context window in tokens. Honors the `[1m]` 1M-context variant; transcripts drop that
    /// suffix, so Opus 4.8 (which the owner runs in 1M mode) defaults to 1M.
    static func contextWindow(_ model: String) -> Int {
        let m = model.lowercased()
        if m.contains("[1m]") || m.contains("1m") { return 1_000_000 }
        if m.contains("opus-4-8") || m.contains("opus-4.8") { return 1_000_000 }
        return 200_000
    }

    /// Cost in USD for a bundle of Anthropic tokens at a model's rate.
    static func anthropicCost(model: String, input: Int, output: Int, cacheWrite: Int, cacheRead: Int) -> Double {
        let r = anthropic(model)
        let i  = Double(input)      / 1_000_000 * r.input
        let o  = Double(output)     / 1_000_000 * r.output
        let cw = Double(cacheWrite) / 1_000_000 * r.cacheWrite
        let cr = Double(cacheRead)  / 1_000_000 * r.cacheRead
        return i + o + cw + cr
    }

    /// Human label for a model id.
    static func shortModel(_ model: String) -> String {
        let m = model.lowercased()
        if m.contains("opus-4-8") || m.contains("opus-4.8") { return "Opus 4.8" }
        if m.contains("opus-4-7") { return "Opus 4.7" }
        if m.contains("opus") { return "Opus" }
        if m.contains("sonnet-4-6") { return "Sonnet 4.6" }
        if m.contains("sonnet") { return "Sonnet" }
        if m.contains("haiku") { return "Haiku" }
        return model
    }
}

/// Editable, persisted plan limits used to draw the Claude proxy rings.
/// Claude exposes no local reset timer, so these are user-calibratable budgets.
enum PlanLimits {

    private static let d = UserDefaults.standard

    /// Cost-weighted token budget for the rolling 5h window (proxy).
    static var claudeFiveHourWeighted: Double {
        get { d.object(forKey: "claudeFiveHourWeighted") as? Double ?? 12_000_000 }
        set { d.set(newValue, forKey: "claudeFiveHourWeighted") }
    }

    /// Cost-weighted token budget for the rolling 7-day window (proxy).
    static var claudeWeeklyWeighted: Double {
        get { d.object(forKey: "claudeWeeklyWeighted") as? Double ?? 200_000_000 }
        set { d.set(newValue, forKey: "claudeWeeklyWeighted") }
    }

    static let claudePlanDefaultLabel = "Max 5×"
}
