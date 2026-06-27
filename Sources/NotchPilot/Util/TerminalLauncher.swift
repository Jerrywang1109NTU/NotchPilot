import AppKit

/// Launches Claude Code sessions in Ghostty — each in its OWN new window, with ZERO permissions.
///
/// macOS Ghostty can't add a tab to the running instance from the CLI, and the GUI-scripting
/// (⌘T) route needs Accessibility. We deliberately avoid that: `open -na Ghostty.app --args -e …`
/// just spawns a fresh Ghostty window running the command — no Accessibility, no Automation, no
/// keychain/signing concerns. Falls back to Terminal.app if Ghostty isn't installed.
enum TerminalLauncher {

    static var workdir: String {
        get { UserDefaults.standard.string(forKey: "sessionWorkdir") ?? defaultDir }
        set { UserDefaults.standard.set(newValue, forKey: "sessionWorkdir") }
    }

    private static var defaultDir: String {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let sandbox = home.appendingPathComponent("Desktop/Claude_Sandbox").path
        return FileManager.default.fileExists(atPath: sandbox) ? sandbox : home.path
    }

    private static let ghosttyApp = "/Applications/Ghostty.app"
    private static let skipPerms = "--dangerously-skip-permissions"

    // MARK: - Public actions

    static func newSession() {
        open(dir: workdir, claudeArgs: skipPerms)
    }

    static func continueSession() {
        open(dir: workdir, claudeArgs: "--continue \(skipPerms)")
    }

    /// Resume a specific session by id, in its own project directory, in a fresh window.
    static func resume(sessionId: String, cwd: String) {
        let dir = cwd.isEmpty ? workdir : cwd
        open(dir: dir, claudeArgs: "--resume \(sessionId) \(skipPerms)")
    }

    // MARK: - Core

    private static func open(dir: String, claudeArgs: String) {
        // `exec zsh -il` keeps the window alive (and usable) after claude exits.
        let command = "cd \(shellQuote(dir)) 2>/dev/null; claude \(claudeArgs); exec zsh -il"
        if FileManager.default.fileExists(atPath: ghosttyApp) {
            // -n = a fresh window/instance; --args -e <cmd> runs it. No permissions needed.
            run("/usr/bin/open", ["-na", "Ghostty.app", "--args", "-e", "zsh", "-l", "-c", command])
        } else {
            let script = "tell application \"Terminal\"\nactivate\ndo script \"\(escapeForAppleScript(command))\"\nend tell"
            run("/usr/bin/osascript", ["-e", script])
        }
    }

    // MARK: - Helpers

    private static func run(_ exe: String, _ args: [String]) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: exe)
        p.arguments = args
        try? p.run()
    }

    private static func escapeForAppleScript(_ s: String) -> String {
        s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
    }

    private static func shellQuote(_ s: String) -> String {
        "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    /// Folder picker for the new-session working directory.
    @discardableResult
    static func chooseWorkdir() -> String? {
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.directoryURL = URL(fileURLWithPath: workdir)
        panel.prompt = L("misc.choose_workdir")
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        workdir = url.path
        return url.path
    }
}
