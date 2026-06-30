import Foundation

/// A condensed view of a project's latest session handoff, for the 会话 tab. `headline` becomes the
/// session row's title (better "list info"); goal/status/next fill the hover bubble (better "hover info").
struct HandoffSummary: Codable, Hashable {
    var headline: String   // ≤~24 Chinese chars — the essence, used as the list-row title
    var goal: String       // one line — what this work aims at
    var status: String     // one line — where it stands now
    var next: String       // one line — the next action
}

/// Turns a project's latest `plans/handoffs/HANDOFF_*.md` into a `HandoffSummary` via a headless
/// `claude -p` call (subscription auth, no API key), cached to disk by file path+mtime so each handoff
/// version is summarized exactly once. Runs synchronously — call it from a detached background task.
enum HandoffSummarizer {

    // MARK: Disk cache (UserDefaults JSON: ["path|mtimeEpoch": HandoffSummary])

    private static let cacheKey = "notchpilot.handoffSummaries.v1"

    private static func key(_ path: String, _ mtime: Date) -> String { "\(path)|\(Int(mtime.timeIntervalSince1970))" }

    private static func loadCache() -> [String: HandoffSummary] {
        guard let raw = UserDefaults.standard.data(forKey: cacheKey),
              let d = try? JSONDecoder().decode([String: HandoffSummary].self, from: raw) else { return [:] }
        return d
    }

    static func cached(path: String, mtime: Date) -> HandoffSummary? { loadCache()[key(path, mtime)] }

    static func store(path: String, mtime: Date, summary: HandoffSummary) {
        var d = loadCache()
        // Drop any stale entries for the same file (older mtimes) so the cache doesn't grow unbounded.
        let prefix = "\(path)|"
        for k in d.keys where k.hasPrefix(prefix) { d[k] = nil }
        d[key(path, mtime)] = summary
        if let raw = try? JSONEncoder().encode(d) { UserDefaults.standard.set(raw, forKey: cacheKey) }
    }

    // MARK: Latest handoff discovery

    /// Newest `plans/handoffs/HANDOFF_*.md` for a session's working dir, by mtime. Looks in `<cwd>/plans/
    /// handoffs/` AND in each immediate subdirectory (`<cwd>/<sub>/plans/handoffs/`) — sessions often run
    /// from a parent/workspace root (e.g. the sandbox) while the handoffs live in a project subfolder.
    static func latestHandoff(cwd: String) -> (path: String, mtime: Date)? {
        guard !cwd.isEmpty else { return nil }
        let fm = FileManager.default
        let root = URL(fileURLWithPath: cwd)

        var dirs = [root.appendingPathComponent("plans/handoffs")]
        // immediate subdirectories (bounded; skip hidden + heavy build/dep dirs)
        if let subs = try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey],
                                                  options: [.skipsHiddenFiles]) {
            let skip: Set<String> = ["node_modules", ".git", "build", "DerivedData", ".build", "Pods"]
            for s in subs.prefix(60) where !skip.contains(s.lastPathComponent) {
                if (try? s.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true {
                    dirs.append(s.appendingPathComponent("plans/handoffs"))
                }
            }
        }

        var best: (path: String, mtime: Date)?
        for dir in dirs {
            guard let items = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey],
                                                          options: [.skipsHiddenFiles]) else { continue }
            for url in items where url.lastPathComponent.hasPrefix("HANDOFF_") && url.pathExtension == "md" {
                let m = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
                if best == nil || m > best!.mtime { best = (url.path, m) }
            }
        }
        return best
    }

    // MARK: Generation (synchronous — run on a detached task)

    private static let schemaJSON = """
    {"type":"object","additionalProperties":false,"properties":{\
    "headline":{"type":"string","description":"≤24 Chinese chars: the single-line essence, used as a session-list row title"},\
    "goal":{"type":"string","description":"one short Chinese line: what this work is trying to achieve"},\
    "status":{"type":"string","description":"one short Chinese line: where it stands right now"},\
    "next":{"type":"string","description":"one short Chinese line: the single next action"}},\
    "required":["headline","goal","status","next"]}
    """

    private static let systemPrompt = """
    你在为一个很小的会话列表 UI 浓缩一份 NotchPilot 工作交接(handoff)。用户消息就是 handoff 全文。\
    产出四个字段：headline(≤24 个汉字，一句话精华，作列表行标题)、goal(一行，这块工作的目标)、\
    status(一行，现在进展到哪了)、next(一行，下一步要做的事)。全部中文、简洁、不要标点堆砌。\
    优先参考 handoff 的 H1 标题、Where We Are / Where We're Going / Status 等部分。
    """

    static func summarize(path: String) -> HandoffSummary? {
        guard let bin = resolveClaude(),
              let text = try? String(contentsOfFile: path, encoding: .utf8), !text.isEmpty else { return nil }
        let input = String(text.prefix(40_000))   // handoffs are ~300 lines; bound the input

        let p = Process()
        p.executableURL = URL(fileURLWithPath: bin)
        let sid = UUID().uuidString
        // Delete this summary's transcript on the way out so it never appears in the 会话 list.
        defer { GenScratch.deleteTranscript(sessionID: sid) }
        p.arguments = [
            "-p", "--output-format", "stream-json", "--verbose",
            "--json-schema", schemaJSON, "--append-system-prompt", systemPrompt,
            "--disallowedTools", "Bash", "Edit", "Write", "NotebookEdit", "Read",
            "Glob", "Grep", "WebFetch", "WebSearch", "TodoWrite", "Task",
            "--session-id", sid,
        ]
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = "\(NSHomeDirectory())/.local/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"
        p.environment = env
        // Same dedicated scratch cwd as AutomationCenter (see GenScratch) so the transcript is
        // filterable/deletable instead of landing in the inherited "/" project folder.
        p.currentDirectoryURL = GenScratch.dir

        let outPipe = Pipe(), inPipe = Pipe(), errPipe = Pipe()
        p.standardOutput = outPipe; p.standardInput = inPipe; p.standardError = errPipe
        do { try p.run() } catch { return nil }
        inPipe.fileHandleForWriting.write(Data(input.utf8))
        try? inPipe.fileHandleForWriting.close()

        // Drain both pipes concurrently (avoid a full-stderr deadlock from --verbose), then parse.
        var outData = Data()
        let g = DispatchGroup()
        g.enter(); DispatchQueue.global().async { outData = (try? outPipe.fileHandleForReading.readToEnd()) ?? Data(); g.leave() }
        g.enter(); DispatchQueue.global().async { _ = (try? errPipe.fileHandleForReading.readToEnd()); g.leave() }
        g.wait()
        p.waitUntilExit()

        for line in outData.split(separator: 0x0A) {
            guard let o = (try? JSONSerialization.jsonObject(with: Data(line))) as? [String: Any],
                  (o["type"] as? String) == "result",
                  let so = o["structured_output"] as? [String: Any] else { continue }
            guard let h = so["headline"] as? String, let goal = so["goal"] as? String,
                  let status = so["status"] as? String, let next = so["next"] as? String else { return nil }
            return HandoffSummary(headline: h, goal: goal, status: status, next: next)
        }
        return nil
    }

    static func resolveClaude() -> String? {
        let c = ["\(NSHomeDirectory())/.local/bin/claude", "/opt/homebrew/bin/claude",
                 "/usr/local/bin/claude", "\(NSHomeDirectory())/.claude/local/claude"]
        return c.first { FileManager.default.isExecutableFile(atPath: $0) }
    }
}
