import Foundation

/// Where NotchPilot's OWN headless CLI calls run (Claude/Codex automation generation + handoff summaries).
///
/// Those calls write a `<session-id>.jsonl` transcript into `~/.claude/projects/**`, which would
/// otherwise show up as a user "session" in the 会话 list. Pinning the child process's cwd to ONE
/// dedicated directory makes every such transcript land in a single, identifiable project folder, so
/// the session list can filter them out and the callers can delete them after use.
///
/// Before this existed the calls inherited the app's cwd (`/` for a LaunchServices-opened .app), so the
/// junk piled up in `~/.claude/projects/-/` — hence the legacy `"/"` filter in `ClaudeSessionStore`.
enum GenScratch {

    /// The pinned working directory for headless generation. Created on first access.
    static let dir: URL = {
        let d = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/NotchPilot/gen", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }()

    /// Claude Code derives a project-folder name from a cwd by replacing every non-alphanumeric
    /// character with `-` (verified: `/Users/x/Claude_Sandbox` → `-Users-x-Claude-Sandbox`).
    static func projectFolderName(for cwd: String) -> String {
        String(cwd.map { ($0.isASCII && ($0.isLetter || $0.isNumber)) ? $0 : "-" })
    }

    /// `~/.claude/projects/<encoded gen dir>/` — where this dir's transcripts are written.
    static var transcriptsDir: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".claude/projects/\(projectFolderName(for: dir.path))", isDirectory: true)
    }

    /// Delete one generation transcript by session id (guarded: only ever a `.jsonl` in our gen folder).
    static func deleteTranscript(sessionID: String) {
        let u = transcriptsDir.appendingPathComponent("\(sessionID).jsonl")
        guard u.pathExtension == "jsonl" else { return }
        try? FileManager.default.removeItem(at: u)
    }
}
