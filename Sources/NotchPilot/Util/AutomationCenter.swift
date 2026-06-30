import Foundation

/// Owns the **快捷动作** chat state + drives headless `claude -p` generations. Created by AppDelegate and
/// injected, so the conversation, the composing flag and the in-flight generation all SURVIVE the panel
/// view being torn down/rebuilt on tab switches and collapse/reopen (the same reason `UIState` exists).
/// Uses the local Claude Code CLI (subscription auth, no API key), tools disabled so generation can only
/// WRITE a script. Streams `--include-partial-messages` text deltas live; multi-turn via `--resume`.
@MainActor
final class AutomationCenter: ObservableObject {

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
    @Published private(set) var messages: [Message] = []
    @Published private(set) var phase: Phase = .idle

    /// The newest unsaved draft (what the 保存 button stores).
    var latestDraft: AutomationDraft? { messages.last(where: { $0.draft != nil })?.draft }

    private var process: Process?
    private var cancelled = false
    /// Session ids of the headless `claude -p` generations behind the CURRENT chat (one per turn —
    /// refines spawn a fresh `--session-id` each time). Their transcripts pollute the 会话 list, so we
    /// delete them once the chat is saved/discarded. Cleared whenever the chat resets.
    private var genSessionIDs: [String] = []

    private final class Box: @unchecked Sendable {
        var draft: AutomationDraft?
        var errText: String?
        var errData = Data()
    }

    static func resolveClaude() -> String? { ClaudeCLI.resolve() }

    // MARK: Conversation control

    /// Open the chat for a brand-new automation (empty transcript).
    func startNew() {
        cancel()
        purgeGenTranscripts()       // discard the previous chat's generation transcripts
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

    func send() {
        let text = intent.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, phase != .generating else { return }
        guard let bin = Self.resolveClaude() else {
            messages.append(Message(role: .assistant, text: L("auto.claude_not_found"), failed: true))
            return
        }
        // Build the generation prompt BEFORE appending (so latestDraft = the PRIOR automation, embedded as
        // context for a refinement — headless `-p` sessions aren't `--resume`-able, so multi-turn works by
        // re-feeding the prior draft each turn). The transcript still shows the user's raw text.
        let genPrompt = buildPrompt(userText: text)
        messages.append(Message(role: .user, text: text))
        intent = ""
        messages.append(Message(role: .assistant, text: "", generating: true))
        phase = .generating; cancelled = false
        run(prompt: genPrompt, bin: bin)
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
        cancelled = true
        process?.terminate(); process = nil
        if phase == .generating {
            if let i = lastAssistant { messages[i].generating = false; if messages[i].text.isEmpty { messages[i].text = L("auto.cancelled") } }
            phase = .idle
        }
    }

    private var lastAssistant: Int? { messages.lastIndex(where: { $0.role == .assistant }) }

    // MARK: Generation

    private func run(prompt: String, bin: String) {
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
            failTurn(L("auto.claude_launch_failed", error.localizedDescription)); return
        }
        inPipe.fileHandleForWriting.write(Data((prompt + "\n").utf8))
        try? inPipe.fileHandleForWriting.close()
        process = p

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
                    case .delta(let t):  Task { @MainActor in self?.appendDelta(t) }
                    case .result(let dr, let isErr, let et):
                        if let dr { box.draft = dr }
                        if isErr { box.errText = et ?? L("auto.gen_error") }
                    case .none: break
                    }
                }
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
            watchdog.cancel()
            p.waitUntilExit()
            let code = p.terminationStatus
            let errStr = String(data: box.errData, encoding: .utf8) ?? ""
            let draft = box.draft, errText = box.errText
            Task { @MainActor in self?.finishTurn(draft: draft, code: code, stderr: errStr, errText: errText) }
        }
    }

    private func appendDelta(_ t: String) {
        guard let i = lastAssistant, messages[i].generating else { return }
        messages[i].text += t
    }

    private func finishTurn(draft: AutomationDraft?, code: Int32, stderr: String, errText: String?) {
        process = nil
        if cancelled { return }
        phase = .idle
        guard let i = lastAssistant else { return }
        messages[i].generating = false
        if let draft {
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

    private func failTurn(_ msg: String) {
        process = nil; phase = .idle
        if let i = lastAssistant { messages[i].generating = false; messages[i].failed = true; messages[i].text = msg }
    }

    // MARK: Parse (pure, runs on the reader thread)

    private enum Parsed { case delta(String), result(AutomationDraft?, Bool, String?), none }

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
