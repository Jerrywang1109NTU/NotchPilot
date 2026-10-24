import Foundation
import Combine

/// Owns the **快捷动作** chat state + drives headless Claude/Codex CLI generations. Created by AppDelegate and
/// injected, so the conversation, the composing flag and the in-flight generation all SURVIVE the panel
/// view being torn down/rebuilt on tab switches and collapse/reopen (the same reason `UIState` exists).
/// Both providers generate the same structured draft; refinement works by re-feeding the previous draft.
@MainActor
final class AutomationCenter: ObservableObject {

    enum Generator: String, CaseIterable, Equatable {
        case claude, codex

        var title: String { self == .claude ? "Claude" : "Codex" }
        var isInstalled: Bool { executablePath != nil }

        fileprivate var executablePath: String? {
            switch self {
            case .claude: return ClaudeCLI.resolve()
            case .codex: return CodexCLI.resolve()
            }
        }

        fileprivate var notFoundKey: String {
            self == .claude ? "auto.claude_not_found" : "auto.codex_not_found"
        }

        fileprivate var launchFailedKey: String {
            self == .claude ? "auto.claude_launch_failed" : "auto.codex_launch_failed"
        }
    }

    struct Message: Identifiable, Equatable {
        let id = UUID()
        var role: Role
        var text: String
        var draft: AutomationDraft?      // an assistant turn may carry a generated automation
        var generating: Bool = false
        var failed: Bool = false
        enum Role { case user, assistant }
    }

    enum Phase: Equatable { case idle, generating }

    @Published var composing = false           // grid ⇄ chat (lives here so it survives view rebuilds)
    @Published var intent = ""                 // current input text
    @Published private(set) var generator: Generator
    @Published private(set) var messages: [Message] = []
    @Published private(set) var phase: Phase = .idle

    /// The newest unsaved draft (what the 保存 button stores).
    var latestDraft: AutomationDraft? { messages.last(where: { $0.draft != nil })?.draft }

    private var process: Process?
    private var activeRequestID: UUID?
    private let defaults: UserDefaults
    /// Session ids of the headless `claude -p` generations behind the CURRENT chat (one per turn —
    /// refines spawn a fresh `--session-id` each time). Their transcripts pollute the 会话 list, so we
    /// delete them once the chat is saved/discarded. Cleared whenever the chat resets.
    private var genSessionIDs: [String] = []

    private final class Box: @unchecked Sendable {
        var draft: AutomationDraft?
        var errText: String?
        var errData = Data()
        private let lock = NSLock()
        private var timeoutReached = false

        var timedOut: Bool {
            get { lock.lock(); defer { lock.unlock() }; return timeoutReached }
            set { lock.lock(); defer { lock.unlock() }; timeoutReached = newValue }
        }
    }

    private static let generatorDefaultsKey = "notchpilot.automation.generator"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let saved = defaults.string(forKey: Self.generatorDefaultsKey).flatMap(Generator.init(rawValue:))
        generator = saved.flatMap { $0.isInstalled ? $0 : nil }
            ?? Generator.allCases.first(where: { $0.isInstalled })
            ?? .claude
    }

    var hasAvailableGenerator: Bool { Generator.allCases.contains(where: { $0.isInstalled }) }

    // MARK: Conversation control

    /// Open the chat for a brand-new automation (empty transcript).
    func startNew() {
        cancel()
        purgeGenTranscripts()       // discard the previous chat's generation transcripts
        if !generator.isInstalled, let fallback = Generator.allCases.first(where: { $0.isInstalled }) {
            selectGenerator(fallback)
        }
        messages = []; intent = ""
        phase = .idle; composing = true
    }

    /// After a button is saved from the conversation, clear it so 新建 starts clean next time. Also
    /// deletes the headless generation session(s) used to create the button so they don't show up in
    /// the 会话 list (the user's explicit ask: "创建按钮之后直接删除用于创建按钮的会话").
    func clearAfterSave() {
        cancel()
        purgeGenTranscripts()
        messages = []; intent = ""
        phase = .idle; composing = false
    }

    /// Delete the transcripts of this chat's generation sessions, then forget their ids.
    private func purgeGenTranscripts() {
        for sid in genSessionIDs { GenScratch.deleteTranscript(sessionID: sid) }
        genSessionIDs.removeAll()
    }

    func closeChat() { composing = false }

    func selectGenerator(_ newGenerator: Generator) {
        guard phase != .generating, newGenerator.isInstalled else { return }
        generator = newGenerator
        defaults.set(newGenerator.rawValue, forKey: Self.generatorDefaultsKey)
    }

    func send() {
        let text = intent.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, phase != .generating else { return }
        let activeGenerator = generator
        guard let bin = activeGenerator.executablePath else {
            messages.append(Message(role: .assistant, text: L(activeGenerator.notFoundKey), failed: true))
            return
        }
        // Build the generation prompt BEFORE appending (so latestDraft = the PRIOR automation, embedded as
        // context for a refinement — headless `-p` sessions aren't `--resume`-able, so multi-turn works by
        // re-feeding the prior draft each turn). The transcript still shows the user's raw text.
        let genPrompt = buildPrompt(userText: text)
        messages.append(Message(role: .user, text: text))
        intent = ""
        messages.append(Message(role: .assistant, text: "", generating: true))
        phase = .generating
        let requestID = UUID()
        activeRequestID = requestID
        switch activeGenerator {
        case .claude: runClaude(prompt: genPrompt, bin: bin, requestID: requestID)
        case .codex: runCodex(prompt: genPrompt, bin: bin, requestID: requestID)
        }
    }

    private func buildPrompt(userText: String) -> String {
        guard let prev = latestDraft else { return userText }
        return """
        这是当前已生成的自动化：
        名称：\(prev.name)
        runner：\(prev.runner.rawValue)
        脚本：
        \(prev.script)

        用户的修改要求：\(userText)
        请基于上面的自动化应用这个修改，输出完整的新自动化。
        """
    }

    func cancel() {
        activeRequestID = nil
        if let process, process.isRunning { process.terminate() }
        process = nil
        if phase == .generating {
            if let i = lastAssistant { messages[i].generating = false; if messages[i].text.isEmpty { messages[i].text = L("auto.cancelled") } }
            phase = .idle
        }
    }

    private var lastAssistant: Int? { messages.lastIndex(where: { $0.role == .assistant }) }

    // MARK: Generation

    private func runClaude(prompt: String, bin: String, requestID: UUID) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: bin)
        let sid = UUID().uuidString
        genSessionIDs.append(sid)               // remember it so we can delete its transcript on save
        p.arguments = [
            "-p", "--output-format", "stream-json", "--verbose", "--include-partial-messages",
            "--json-schema", NotchAutomation.schemaJSON,
            "--append-system-prompt", NotchAutomation.systemPrompt,
            "--disallowedTools", "Bash", "Edit", "Write", "NotebookEdit", "Read",
            "Glob", "Grep", "WebFetch", "WebSearch", "TodoWrite", "Task",
            "--session-id", sid,
        ]
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = "\(NSHomeDirectory())/.local/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"
        p.environment = env
        // Pin the cwd so the transcript lands in our dedicated, filterable/deletable gen folder
        // (otherwise it inherits "/" and pollutes the 会话 list under a "/" group).
        p.currentDirectoryURL = GenScratch.dir

        let outPipe = Pipe(), inPipe = Pipe(), errPipe = Pipe()
        p.standardOutput = outPipe; p.standardInput = inPipe; p.standardError = errPipe
        do { try p.run() } catch {
            failTurn(L(Generator.claude.launchFailedKey, error.localizedDescription), requestID: requestID); return
        }
        process = p
        Self.writePrompt(prompt, to: inPipe)

        // Watchdog: a stuck generation (network down, hung model, expired token, captive portal) must
        // not spin on 思考中 forever — terminate after 90s so the turn fails cleanly.
        let watchdog = DispatchWorkItem { [weak p] in if let p, p.isRunning { p.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + 90, execute: watchdog)

        let outH = outPipe.fileHandleForReading, errH = errPipe.fileHandleForReading
        let box = Box()
        let group = DispatchGroup()

        group.enter()
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var buf = Data()
            while true {
                let d = outH.availableData
                if d.isEmpty { break }
                buf.append(d)
                while let nl = buf.firstIndex(of: 0x0A) {
                    let line = buf.subdata(in: buf.startIndex..<nl)
                    buf.removeSubrange(buf.startIndex...nl)
                    if line.isEmpty { continue }
                    switch Self.parse(line) {
                    case .delta(let t):  Task { @MainActor in self?.appendDelta(t, requestID: requestID) }
                    case .result(let dr, let isErr, let et):
                        if let dr { box.draft = dr }
                        if isErr { box.errText = et ?? L("auto.gen_error") }
                    case .none: break
                    }
                }
            }
            if case .result(let draft, let isError, let errorText) = Self.parse(buf) {
                if let draft { box.draft = draft }
                if isError { box.errText = errorText ?? L("auto.gen_error") }
            }
            group.leave()
        }
        group.enter()
        DispatchQueue.global(qos: .utility).async {
            var e = Data()
            while true { let d = errH.availableData; if d.isEmpty { break }; e.append(d) }
            box.errData = e; group.leave()
        }
        group.notify(queue: .global()) { [weak self] in
            p.waitUntilExit()
            watchdog.cancel()
            let code = p.terminationStatus
            let errStr = String(data: box.errData, encoding: .utf8) ?? ""
            let draft = box.draft, errText = box.errText
            Task { @MainActor in self?.finishTurn(draft: draft, code: code, stderr: errStr, errText: errText, requestID: requestID) }
        }
    }

    private func runCodex(prompt: String, bin: String, requestID: UUID) {
        let fm = FileManager.default
        let tempDir = fm.temporaryDirectory
            .appendingPathComponent("notchpilot-codex-\(UUID().uuidString)", isDirectory: true)
        let schemaURL = tempDir.appendingPathComponent("automation-schema.json")
        let resultURL = tempDir.appendingPathComponent("automation-result.json")

        do {
            try fm.createDirectory(at: tempDir, withIntermediateDirectories: true)
            try Data(NotchAutomation.schemaJSON.utf8).write(to: schemaURL, options: .atomic)
        } catch {
            try? fm.removeItem(at: tempDir)
            failTurn(L(Generator.codex.launchFailedKey, error.localizedDescription), requestID: requestID)
            return
        }

        let p = Process()
        p.executableURL = URL(fileURLWithPath: bin)
        p.arguments = [
            "exec", "--ephemeral", "--ignore-user-config", "--ignore-rules",
            "--disable", "plugins", "-c", "model_reasoning_effort=\"low\"",
            "--sandbox", "read-only", "--skip-git-repo-check",
            "--cd", GenScratch.dir.path,
            "--output-schema", schemaURL.path,
            "--output-last-message", resultURL.path,
            "--color", "never", "--json", "-",
        ]
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = "\(NSHomeDirectory())/.local/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"
        p.environment = env
        p.currentDirectoryURL = GenScratch.dir

        let outPipe = Pipe(), inPipe = Pipe(), errPipe = Pipe()
        p.standardOutput = outPipe; p.standardInput = inPipe; p.standardError = errPipe
        do { try p.run() } catch {
            try? fm.removeItem(at: tempDir)
            failTurn(L(Generator.codex.launchFailedKey, error.localizedDescription), requestID: requestID)
            return
        }

        let codexPrompt = """
        \(NotchAutomation.systemPrompt)

        Do not use tools or inspect files. Generate the automation only.
        USER REQUEST:
        \(prompt)
        """
        process = p
        Self.writePrompt(codexPrompt, to: inPipe)

        let outH = outPipe.fileHandleForReading, errH = errPipe.fileHandleForReading
        let box = Box()
        let group = DispatchGroup()
        let watchdog = DispatchWorkItem { [weak p, weak box] in
            guard let p, p.isRunning else { return }
            box?.timedOut = true
            p.terminate()
        }
        DispatchQueue.global().asyncAfter(deadline: .now() + 180, execute: watchdog)

        group.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            var buffer = Data()
            while true {
                let data = outH.availableData
                if data.isEmpty { break }
                buffer.append(data)
                while let newline = buffer.firstIndex(of: 0x0A) {
                    let line = buffer.subdata(in: buffer.startIndex..<newline)
                    buffer.removeSubrange(buffer.startIndex...newline)
                    if let error = Self.parseCodexError(line) { box.errText = error }
                }
            }
            if let error = Self.parseCodexError(buffer) { box.errText = error }
            group.leave()
        }
        group.enter()
        DispatchQueue.global(qos: .utility).async {
            while !errH.availableData.isEmpty {}
            group.leave()
        }
        group.notify(queue: .global()) { [weak self] in
            p.waitUntilExit()
            watchdog.cancel()
            let code = p.terminationStatus
            let resultData = try? Data(contentsOf: resultURL)
            let draft = resultData.flatMap(Self.parseCodexResult)
            let errorText: String? = box.timedOut ? L("auto.codex_timeout")
                : (code != 0 ? box.errText : (draft == nil ? L("auto.codex_invalid_output") : nil))
            try? fm.removeItem(at: tempDir)
            Task { @MainActor in self?.finishTurn(draft: draft, code: code, stderr: "", errText: errorText, requestID: requestID) }
        }
    }

    nonisolated private static func writePrompt(_ prompt: String, to pipe: Pipe) {
        // A long refinement must not block the main thread while the CLI reads stdin.
        DispatchQueue.global(qos: .utility).async {
            try? pipe.fileHandleForWriting.write(contentsOf: Data((prompt + "\n").utf8))
            try? pipe.fileHandleForWriting.close()
        }
    }

    private func appendDelta(_ t: String, requestID: UUID) {
        guard activeRequestID == requestID, let i = lastAssistant, messages[i].generating else { return }
        messages[i].text += t
    }

    private func finishTurn(draft: AutomationDraft?, code: Int32, stderr: String, errText: String?, requestID: UUID) {
        // Cancelled processes can finish after a new generation has already started.
        guard activeRequestID == requestID else { return }
        activeRequestID = nil
        process = nil
        phase = .idle
        guard let i = lastAssistant else { return }
        messages[i].generating = false
        if let draft, code == 0, errText == nil {
            messages[i].draft = draft
            if messages[i].text.isEmpty { messages[i].text = L("auto.generated", draft.name) }
        } else {
            messages[i].failed = true
            if let errText {
                messages[i].text = errText
            } else if messages[i].text.isEmpty {
                let tail = stderr.split(separator: "\n").suffix(2).joined(separator: " ")
                messages[i].text = tail.isEmpty ? L("auto.gen_failed", Int(code)) : tail
            }
        }
    }

    private func failTurn(_ msg: String, requestID: UUID) {
        guard activeRequestID == requestID else { return }
        activeRequestID = nil
        process = nil; phase = .idle
        if let i = lastAssistant { messages[i].generating = false; messages[i].failed = true; messages[i].text = msg }
    }

    // MARK: Parse (pure, runs on the reader thread)

    private enum Parsed { case delta(String), result(AutomationDraft?, Bool, String?), none }

    nonisolated private static func parseCodexError(_ data: Data) -> String? {
        guard let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let type = object["type"] as? String, ["error", "turn.failed"].contains(type) else { return nil }
        let nested = object["error"] as? [String: Any]
        return (object["message"] as? String) ?? (nested?["message"] as? String) ?? (object["error"] as? String)
    }

    nonisolated private static func parseCodexResult(_ data: Data) -> AutomationDraft? {
        if let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
            return AutomationDraft(structuredOutput: object)
        }
        guard let text = String(data: data, encoding: .utf8),
              let start = text.firstIndex(of: "{"), let end = text.lastIndex(of: "}"), start <= end else { return nil }
        let json = Data(text[start...end].utf8)
        guard let object = (try? JSONSerialization.jsonObject(with: json)) as? [String: Any] else { return nil }
        return AutomationDraft(structuredOutput: object)
    }

    nonisolated private static func parse(_ line: Data) -> Parsed {
        guard let o = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any] else { return .none }
        switch o["type"] as? String {
        case "stream_event":
            if let se = o["event"] as? [String: Any], (se["type"] as? String) == "content_block_delta",
               let delta = se["delta"] as? [String: Any], (delta["type"] as? String) == "text_delta",
               let t = delta["text"] as? String, !t.isEmpty {
                return .delta(t)
            }
        case "result":
            var dr: AutomationDraft?
            if let so = o["structured_output"] as? [String: Any] { dr = AutomationDraft(structuredOutput: so) }
            let isErr = (o["is_error"] as? Bool) == true
            return .result(dr, isErr, isErr ? (o["result"] as? String) : nil)
        default: break
        }
        return .none
    }
}
