import Foundation

/// A saved automation: a one-tap button on the dashboard that runs a frozen, already-reviewed script.
/// Persisted inside `ConfigData.automations` (UserDefaults JSON via AppConfig).
struct AutomationButton: Codable, Equatable, Identifiable {
    var id = UUID()
    var name: String            // short label, e.g. "发周报邮件"
    var icon: String            // SF Symbol name, e.g. "envelope.fill"
    var runner: Runner
    var script: String          // the complete, frozen script body (reviewed at save time)
    var summary: String         // one-line description (shown on the button / tooltip)
    var createdAt = Date()
    var lastRun: Date? = nil

    enum Runner: String, Codable, Equatable {
        case zsh         // shell script (open URLs/files, CLI, `shortcuts run`)
        case osascript   // AppleScript (control Mail/Calendar/System apps)
    }
}

/// The structured result Claude returns from a generation turn (before it's saved as a button). Maps
/// 1:1 to the `--json-schema` we pass to `claude -p`, parsed from the stream's `result.structured_output`.
struct AutomationDraft: Equatable {
    var name: String
    var icon: String
    var runner: AutomationButton.Runner
    var script: String
    var summary: String

    init(name: String, icon: String, runner: AutomationButton.Runner, script: String, summary: String) {
        self.name = name; self.icon = icon; self.runner = runner; self.script = script; self.summary = summary
    }

    /// Parse from the CLI's `structured_output` object (lenient: bad icon → a default SF Symbol).
    init?(structuredOutput o: [String: Any]) {
        guard let name = o["name"] as? String,
              let script = o["script"] as? String,
              let summary = o["summary"] as? String else { return nil }
        let runnerStr = (o["runner"] as? String) ?? "zsh"
        self.runner = AutomationButton.Runner(rawValue: runnerStr) ?? .zsh
        self.name = name
        self.script = script
        self.summary = summary
        // The model sometimes returns an emoji; fall back to a sensible SF Symbol if it's not one.
        let rawIcon = (o["icon"] as? String) ?? "bolt.fill"
        self.icon = AutomationDraft.looksLikeSFSymbol(rawIcon) ? rawIcon : "bolt.fill"
    }

    private static func looksLikeSFSymbol(_ s: String) -> Bool {
        // SF Symbol names are ASCII lowercase words separated by dots; reject emoji / non-ASCII.
        !s.isEmpty && s.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "." || $0 == "-") }
    }

    func asButton() -> AutomationButton {
        AutomationButton(name: name, icon: icon, runner: runner, script: script, summary: summary)
    }
}

/// The generation contract + a static safety scan. Centralizes the `--json-schema` and the system
/// prompt that turns a headless `claude -p` into "a NotchPilot automation generator".
enum NotchAutomation {

    /// JSON Schema handed to `claude -p --json-schema` → forces the structured output we parse.
    static let schemaJSON = """
    {"type":"object","additionalProperties":false,"properties":{\
    "name":{"type":"string","description":"Short Chinese label for the button, e.g. 发周报邮件"},\
    "icon":{"type":"string","description":"A valid SF Symbol name (NOT an emoji), e.g. envelope.fill, safari, calendar, terminal"},\
    "runner":{"type":"string","enum":["zsh","osascript"],"description":"osascript for AppleScript (Mail/Calendar/system apps), zsh for shell (open URLs/files, CLI, shortcuts run)"},\
    "script":{"type":"string","description":"The complete, self-contained, runnable script body"},\
    "summary":{"type":"string","description":"One Chinese sentence describing exactly what running it does"}},\
    "required":["name","icon","runner","script","summary"]}
    """

    /// Appended to the headless session's system prompt. Tools are disabled at the CLI level too, so the
    /// model can only WRITE a script, never execute anything during generation.
    static let systemPrompt = """
    You are NotchPilot's automation generator. The user describes, in natural language, a macOS automation \
    they want as a one-tap button. Produce exactly ONE self-contained automation via the structured output.
    RULES:
    - `icon` MUST be a real SF Symbol name (e.g. envelope.fill, safari, calendar, doc.text, terminal, \
    bell.fill) — NEVER an emoji.
    - `runner`: use `osascript` for AppleScript that controls apps (Mail, Calendar, Notes, System Events); \
    use `zsh` for shell actions (open a URL/file with `open`, run a CLI tool, `shortcuts run "Name"`).
    - `script` must be the COMPLETE runnable body, self-contained, idempotent where possible, with graceful \
    handling if a permission is denied.
    - SAFETY: only user-space, non-destructive actions. NEVER use sudo, `rm -rf`, dd, mkfs, `curl … | sh`, \
    writing to /dev, or anything that could destroy data or escalate privileges. If the request is \
    destructive or needs secrets you don't have, return a safe no-op script and explain the limitation in `summary`.
    - If key details are missing (recipient, subject, URL…), make a reasonable assumption and state it in \
    `summary` rather than failing — the user reviews the script before saving.
    - Keep `name` and `summary` in Chinese.
    """

    /// Conservative static scan run at SAVE time. Since runs are confirm-free, genuinely destructive
    /// scripts are refused at the save boundary instead (the generator is told to avoid them anyway).
    static func isDangerous(_ script: String) -> Bool {
        let s = script.lowercased()
        // Unambiguously destructive / privilege-escalating primitives — blocked outright. (curl/wget are
        // NOT here: a download alone is fine; only piping it into a shell is fatal — handled separately.)
        // NOTE: do NOT flag a bare ">/dev/" — it matches the safe, ubiquitous `>/dev/null 2>&1`.
        // Raw-device writes are caught specifically via "/dev/disk" / "/dev/rdisk" (+ dd/mkfs/diskutil).
        let needles = ["sudo ", "rm -rf", "rm -fr", "mkfs", " dd ", "dd if=", "/dev/disk", "/dev/rdisk",
                       "| sh", "|sh", "| bash", "|bash", "diskutil erase", "diskutil partitiondisk",
                       "diskutil reformat", "launchctl", "killall -9", "chmod -r 777", "shutdown",
                       "reboot", ":(){"]
        if needles.contains(where: { s.contains($0) }) {
            return true
        }
        // curl/wget alone aren't fatal, but piping a download into a shell is — flag the pipe-to-shell case.
        if (s.contains("curl") || s.contains("wget")) && (s.contains("| sh") || s.contains("|sh") || s.contains("| bash") || s.contains("|bash")) {
            return true
        }
        return false
    }
}
