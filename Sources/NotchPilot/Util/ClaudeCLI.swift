import Foundation

/// Single source of truth for locating the user's `claude` CLI. GUI apps don't inherit the login
/// PATH, so we probe the known install locations directly. A fresh public user who installed the
/// .app but NOT the CLI has none of these → features that shell out to `claude` must gate on this.
enum ClaudeCLI {
    static func resolve() -> String? {
        let candidates = [
            "\(NSHomeDirectory())/.local/bin/claude",
            "/opt/homebrew/bin/claude",
            "/usr/local/bin/claude",
            "\(NSHomeDirectory())/.claude/local/claude",
        ]
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    static var isInstalled: Bool { resolve() != nil }
}
