import Foundation
import SwiftUI

// File-scope (nonisolated) so the off-main scan/recap helpers can read them.
private let kHeadBudget = 131_072
private let kTailSpan: UInt64 = 160_000
/// The list title/summary/cwd live in the first handful of JSONL lines, so the per-file scan reads a
/// small head — keeps a wide time window (hundreds of files) snappy and the day-slider responsive.
private let kMetaBudget = 32_768

/// One resumable Claude Code session (a `<id>.jsonl` under ~/.claude/projects/<proj>/).
struct SessionInfo: Identifiable, Hashable {
    let id: String        // session UUID == filename stem; resume via `claude --resume <id>`
    let title: String     // summary row, else first user message, else "(无标题)"
    let cwd: String        // real working dir (from the transcript) — resume cd's here
    let modified: Date
    let path: String       // EXACT file path — delete uses this, never a reconstructed one
    let size: Int64        // transcript byte size — a rough "how long was this session"
    /// All transcript paths in this group that share this title (newest-first; includes `path`). The
    /// list dedups same-title sessions to one visible row, so deleting must purge the hidden siblings
    /// too — otherwise the next identical session just pops back in (the "undeletable" whack-a-mole).
    var dupePaths: [String] = []
}

/// Sessions that share a working directory.
struct SessionGroup: Identifiable {
    let id: String        // the cwd
    let name: String      // display name (last path component of cwd)
    let sessions: [SessionInfo]
    var modified: Date { sessions.first?.modified ?? .distantPast }
}

/// A glance at a session: fuller title + where it left off. Loaded lazily on hover.
struct SessionRecap: Hashable {
    let fullTitle: String      // first user prompt, less aggressively clipped
    let lastUser: String       // most recent user turn
    let lastAssistant: String  // most recent assistant turn (where it left off)
}

/// Lists recent Claude sessions grouped by project. Scans on a background task and
/// publishes on the main actor; only the newest `cap` files are title-parsed (cheap: a
/// bounded prefix read each), so the panel stays responsive even with hundreds of sessions.
@MainActor
final class ClaudeSessionStore: ObservableObject {
    @Published var groups: [SessionGroup] = []
    @Published var recaps: [String: SessionRecap] = [:]   // by session id, lazily filled on hover
    /// Handoff-derived summary for the NEWEST session of each project that has `plans/handoffs/`. When
    /// present, the row shows the handoff headline as its title and the bubble shows goal/status/next.
    @Published var handoffSummaries: [String: HandoffSummary] = [:]   // by session id

    private let projectsDir = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".claude/projects")
    /// Only sessions modified within this many days are shown (user-tunable via the slider). Replaces
    /// the old fixed 40-file cap that hid older sessions until you deleted newer ones.
    @Published var windowDays: Int = 14
    private let parseCap = 250                 // perf guard: title-parse at most this many files
    private var scanToken = 0                 // drops results from superseded scans
    private var loadingRecaps = Set<String>() // in-flight recap reads (dedup before completion)

    /// Change the time window and re-scan.
    func setWindow(_ days: Int) {
        let d = max(1, min(60, days))
        guard d != windowDays else { return }
        windowDays = d
        refresh()
    }

    func refresh() {
        scanToken += 1
        let token = scanToken
        let dir = projectsDir, days = windowDays, parseCap = parseCap
        Task.detached(priority: .utility) { [weak self] in
            let groups = Self.scan(projectsDir: dir, days: days, parseCap: parseCap)

            // For each project group, find its latest handoff and map it to the group's NEWEST session.
            var handoffOf: [String: (path: String, mtime: Date)] = [:]   // sessionId → handoff
            for g in groups {
                guard let newest = g.sessions.first,
                      let h = HandoffSummarizer.latestHandoff(cwd: g.id) else { continue }
                handoffOf[newest.id] = h
            }
            // Handoff data is ADDITIVE enrichment, NOT a filter: show ALL scanned sessions grouped by
            // project, and where a project happens to have a handoff, the newest session's row/bubble
            // is enriched with its summary. (A public user has no handoff files — the earlier
            // handoff-only filter made the whole 会话 tab permanently empty for everyone but the author.)
            // Cache hits resolve instantly; misses are generated below (one claude call each).
            var ready: [String: HandoffSummary] = [:]
            var misses: [(sid: String, path: String, mtime: Date)] = []
            for (sid, h) in handoffOf {
                if let c = HandoffSummarizer.cached(path: h.path, mtime: h.mtime) { ready[sid] = c }
                else { misses.append((sid, h.path, h.mtime)) }
            }

            await MainActor.run { [weak self] in
                guard let self, token == self.scanToken else { return }
                self.groups = groups
                self.handoffSummaries = ready
            }

            // Generate the misses serially (avoid spawning many claude processes); publish as each lands.
            for m in misses {
                guard let summary = HandoffSummarizer.summarize(path: m.path) else { continue }
                HandoffSummarizer.store(path: m.path, mtime: m.mtime, summary: summary)
                await MainActor.run { [weak self] in
                    guard let self, token == self.scanToken else { return }
                    self.handoffSummaries[m.sid] = summary
                }
            }
        }
    }

    /// Lazily load (and cache) the hover recap for a session — guarded against duplicate
    /// in-flight reads (rapid hovers).
    func loadRecap(_ s: SessionInfo) {
        guard recaps[s.id] == nil, loadingRecaps.insert(s.id).inserted else { return }
        let path = s.path, id = s.id
        Task.detached(priority: .userInitiated) { [weak self] in
            let r = Self.recap(path: path)
            await MainActor.run { [weak self] in
                self?.recaps[id] = r
                self?.loadingRecaps.remove(id)
            }
        }
    }

    /// PERMANENTLY delete a session's transcript file (global — it then vanishes from
    /// `claude --resume` everywhere too). Hard-guarded — symlinks are resolved and the real
    /// target must live inside ~/.claude/projects and end in .jsonl — so a bad path can never
    /// wipe something else. The UI requires an explicit confirm before calling this.
    @discardableResult
    func delete(_ s: SessionInfo) -> Bool {
        let root = projectsDir.resolvingSymlinksInPath().standardizedFileURL
        let targets = s.dupePaths.isEmpty ? [s.path] : s.dupePaths
        let now = Date()
        var cleared = Set<String>()   // paths now gone from the list (deleted or already-missing)
        for p in targets {
            let url = URL(fileURLWithPath: p).resolvingSymlinksInPath().standardizedFileURL
            // Hard guard: only ever touch a .jsonl inside ~/.claude/projects.
            guard url.pathExtension == "jsonl", url.path.hasPrefix(root.path + "/") else { continue }
            // Protect a transcript being written RIGHT NOW (the live session — possibly this very one).
            if let m = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate,
               now.timeIntervalSince(m) < 300 { continue }
            if FileManager.default.fileExists(atPath: url.path) {
                if (try? FileManager.default.removeItem(at: url)) != nil { cleared.insert(p) }
            } else {
                cleared.insert(p)   // already gone = success (drop the stale row)
            }
        }
        guard !cleared.isEmpty else { return false }   // nothing removable (e.g. all protected as live)
        recaps[s.id] = nil
        groups = groups.compactMap { g in
            let kept = g.sessions.filter { !cleared.contains($0.path) }
            return kept.isEmpty ? nil : SessionGroup(id: g.id, name: g.name, sessions: kept)
        }.sorted { $0.modified > $1.modified }
        refresh()
        return true
    }

    // MARK: - Scan (off-main)

    nonisolated private static func scan(projectsDir: URL, days: Int, parseCap: Int) -> [SessionGroup] {
        let fm = FileManager.default
        guard let en = fm.enumerator(at: projectsDir,
                                     includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey],
                                     options: [.skipsHiddenFiles]) else { return [] }
        let cutoff = Date().addingTimeInterval(-Double(days) * 86_400)
        var files: [(url: URL, mtime: Date, size: Int64)] = []
        for case let u as URL in en where u.pathExtension == "jsonl" {
            let rv = try? u.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey])
            let m = rv?.contentModificationDate ?? .distantPast
            guard m >= cutoff else { continue }   // time-window filter: show everything within N days
            files.append((u, m, Int64(rv?.fileSize ?? 0)))
        }
        // Title-parse only the newest `parseCap` within the window, so a wide window stays responsive.
        let recent = files.sorted { $0.mtime > $1.mtime }.prefix(parseCap)

        let genCwd = GenScratch.dir.path
        var byCwd: [String: [SessionInfo]] = [:]
        for f in recent {
            let meta = metadata(of: f.url)
            // Hide NotchPilot's OWN headless `claude -p` transcripts (automation-button generation +
            // handoff summaries). New ones run in the dedicated gen cwd; legacy ones (before the cwd was
            // pinned) inherited "/" — neither is ever a real user session. (No real session runs from "/".)
            if meta.cwd == genCwd || meta.cwd == "/" { continue }
            let cwd = meta.cwd.isEmpty ? L("misc.unknown_dir") : meta.cwd
            let info = SessionInfo(id: f.url.deletingPathExtension().lastPathComponent,
                                   title: meta.title,
                                   cwd: meta.cwd,
                                   modified: f.mtime,
                                   path: f.url.path,
                                   size: f.size)
            byCwd[cwd, default: []].append(info)
        }

        let perGroupCap = 100
        let groups = byCwd.map { cwd, sessions -> SessionGroup in
            // Newest first, then collapse same-title sessions to just the latest (auto-review
            // loops spawn many identically-named runs; the user only wants the latest progress).
            let sorted = sessions.sorted { $0.modified > $1.modified }
            // Collect every path per title (newest-first) so a representative carries its hidden siblings.
            var pathsByTitle: [String: [String]] = [:]
            for s in sorted { pathsByTitle[s.title, default: []].append(s.path) }
            var seenTitles = Set<String>()
            var deduped: [SessionInfo] = []
            for s in sorted where seenTitles.insert(s.title).inserted {
                var rep = s
                rep.dupePaths = pathsByTitle[s.title] ?? [s.path]
                deduped.append(rep)
                if deduped.count >= perGroupCap { break }
            }
            let name = cwd == L("misc.unknown_dir") ? cwd : (URL(fileURLWithPath: cwd).lastPathComponent)
            return SessionGroup(id: cwd, name: name.isEmpty ? cwd : name, sessions: deduped)
        }
        return groups.sorted { $0.modified > $1.modified }
    }

    /// Title + cwd from a bounded prefix (first user message / summary live near the top).
    nonisolated private static func metadata(of url: URL) -> (title: String, cwd: String) {
        guard let h = try? FileHandle(forReadingFrom: url) else { return (L("misc.untitled"), "") }
        defer { try? h.close() }
        let data = (try? h.read(upToCount: kMetaBudget)) ?? Data()
        // Lossy decode: a multibyte char cut at the 128KB boundary must not nuke the whole read.
        let text = String(decoding: data, as: UTF8.self)

        var cwd = ""
        var title = ""
        var summary = ""
        for line in text.split(separator: "\n", omittingEmptySubsequences: true) {
            guard let d = line.data(using: .utf8),
                  let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { continue }
            if cwd.isEmpty, let c = o["cwd"] as? String { cwd = c }
            if summary.isEmpty, (o["type"] as? String) == "summary", let s = o["summary"] as? String {
                summary = s
            }
            if title.isEmpty, (o["type"] as? String) == "user",
               let msg = o["message"] as? [String: Any] {
                if let t = userText(msg["content"]) { title = t }
            }
            if !cwd.isEmpty && !summary.isEmpty && !title.isEmpty { break }
        }
        let chosen = !summary.isEmpty ? summary : (!title.isEmpty ? title : L("session.untitled"))
        return (clip(chosen), cwd)
    }

    /// Recap from head (full first prompt) + tail (last user/assistant turn).
    nonisolated private static func recap(path: String) -> SessionRecap {
        let url = URL(fileURLWithPath: path)
        // head — fuller first prompt
        var fullTitle = ""
        if let h = try? FileHandle(forReadingFrom: url) {
            let data = (try? h.read(upToCount: kHeadBudget)) ?? Data()
            try? h.close()
            let text = String(decoding: data, as: UTF8.self)
            for line in text.split(separator: "\n", omittingEmptySubsequences: true) {
                guard let d = line.data(using: .utf8),
                      let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
                      (o["type"] as? String) == "user",
                      let msg = o["message"] as? [String: Any],
                      let t = userText(msg["content"]) else { continue }
                fullTitle = clip(t, 240); break
            }
        }
        // tail — last user + last assistant turn
        var lastUser = "", lastAssistant = ""
        if let h = try? FileHandle(forReadingFrom: url) {
            let size = (try? h.seekToEnd()) ?? 0
            try? h.seek(toOffset: size > kTailSpan ? size - kTailSpan : 0)
            let data = (try? h.readToEnd()) ?? Data()
            try? h.close()
            // Lossy decode (the slice starts mid-character when we seeked into the middle).
            let text = String(decoding: data, as: UTF8.self)
            var lines = text.split(separator: "\n", omittingEmptySubsequences: true).map(String.init)
            if size > kTailSpan && !lines.isEmpty { lines.removeFirst() }  // drop the partial first line
            for line in lines {
                guard let d = line.data(using: .utf8),
                      let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
                      let msg = o["message"] as? [String: Any] else { continue }
                switch o["type"] as? String {
                case "user":      if let t = userText(msg["content"]) { lastUser = clip(t, 200) }
                case "assistant": if let t = assistantText(msg["content"]) { lastAssistant = clip(t, 280) }
                default: break
                }
            }
        }
        return SessionRecap(fullTitle: fullTitle.isEmpty ? L("session.untitled") : fullTitle,
                            lastUser: lastUser, lastAssistant: lastAssistant)
    }

    /// Pull display text out of a user message's `content` (string, or array of blocks).
    /// Skips slash-command / caveat boilerplate and tool results.
    nonisolated private static func userText(_ content: Any?) -> String? {
        func usable(_ s: String) -> String? {
            let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
            if t.isEmpty || t.hasPrefix("<") || t.hasPrefix("Caveat:") { return nil }
            return t
        }
        if let s = content as? String { return usable(s) }
        if let arr = content as? [[String: Any]] {
            for block in arr where (block["type"] as? String) == "text" {
                if let s = block["text"] as? String, let u = usable(s) { return u }
            }
        }
        return nil
    }

    /// Assistant text blocks (skip thinking/tool_use); joined.
    nonisolated private static func assistantText(_ content: Any?) -> String? {
        if let s = content as? String {
            let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
            return t.isEmpty ? nil : t
        }
        if let arr = content as? [[String: Any]] {
            let texts = arr.compactMap { b -> String? in
                (b["type"] as? String) == "text" ? (b["text"] as? String) : nil
            }
            let joined = texts.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
            return joined.isEmpty ? nil : joined
        }
        return nil
    }

    nonisolated private static func clip(_ s: String, _ n: Int = 64) -> String {
        let one = s.replacingOccurrences(of: "\n", with: " ")
                   .trimmingCharacters(in: .whitespacesAndNewlines)
        return one.count > n ? String(one.prefix(n)) + "…" : one
    }
}
