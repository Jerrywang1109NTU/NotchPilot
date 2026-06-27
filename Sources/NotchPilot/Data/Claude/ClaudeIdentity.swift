import Foundation

/// Who is logged into Claude Code, read from ~/.claude.json → oauthAccount.
struct ClaudeIdentity {
    let email: String?
    let displayName: String?
    let organizationName: String?
    let billingType: String?
    let planLabel: String
    let authed: Bool

    static func load() -> ClaudeIdentity {
        let u = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude.json")
        guard let data = try? Data(contentsOf: u),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return ClaudeIdentity(email: nil, displayName: nil, organizationName: nil,
                                  billingType: nil, planLabel: "—", authed: false)
        }
        let oa = root["oauthAccount"] as? [String: Any]
        let email = oa?["emailAddress"] as? String
        let display = oa?["displayName"] as? String
        let org = oa?["organizationName"] as? String
        let billing = oa?["billingType"] as? String
        let orgType = (oa?["organizationType"] as? String) ?? ""
        let tier = (oa?["organizationRateLimitTier"] as? String) ?? ""
        return ClaudeIdentity(
            email: email,
            displayName: display,
            organizationName: org,
            billingType: billing,
            planLabel: planLabel(orgType: orgType, tier: tier, billing: billing),
            authed: oa != nil)
    }

    private static func planLabel(orgType: String, tier: String, billing: String?) -> String {
        let t = (orgType + " " + tier).lowercased()
        if t.contains("max") && t.contains("5x") { return "Max 5×" }
        if t.contains("max") && t.contains("20x") { return "Max 20×" }
        if t.contains("max") { return "Max" }
        if t.contains("pro") { return "Pro" }
        if t.contains("team") { return "Team" }
        if t.contains("enterprise") { return "Enterprise" }
        if let b = billing, !b.isEmpty { return b.capitalized }
        return "Claude"
    }
}
