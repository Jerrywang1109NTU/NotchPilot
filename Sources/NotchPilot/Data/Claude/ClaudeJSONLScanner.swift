import Foundation

/// Per-model token tallies.
struct TokenTotals {
    var input = 0
    var output = 0
    var cacheCreation = 0
    var cacheRead = 0

    var total: Int { input + output + cacheCreation + cacheRead }
    /// Cost-weighted "effective tokens": cache reads are ~10× cheaper, so weight them down.
    var weighted: Double { Double(input + output + cacheCreation) + 0.1 * Double(cacheRead) }

    mutating func add(_ o: TokenTotals) {
        input += o.input; output += o.output
        cacheCreation += o.cacheCreation; cacheRead += o.cacheRead
    }
}

enum ClaudeUsageMath {
    static func cost(_ perModel: [String: TokenTotals]) -> Double {
        perModel.reduce(0.0) { acc, kv in
            acc + Pricing.anthropicCost(model: kv.key,
                                        input: kv.value.input,
                                        output: kv.value.output,
                                        cacheWrite: kv.value.cacheCreation,
                                        cacheRead: kv.value.cacheRead)
        }
    }
    static func total(_ perModel: [String: TokenTotals]) -> Int {
        perModel.values.reduce(0) { $0 + $1.total }
    }
    static func weighted(_ perModel: [String: TokenTotals]) -> Double {
        perModel.values.reduce(0) { $0 + $1.weighted }
    }
}

struct DayBucket: Identifiable {
    let date: Date
    let tokens: Int
    let weighted: Double
    let cost: Double
    var id: Date { date }
}

struct ClaudeScanResult {
    var window5h: [String: TokenTotals] = [:]
    var oldest5h: Date?
    var today: [String: TokenTotals] = [:]
    var last7Days: [DayBucket] = []
    var contextModel: String?
    var contextUsed: Int = 0
    var contextWindow: Int = 200_000
    var generatedAt = Date()

    var weighted5h: Double { ClaudeUsageMath.weighted(window5h) }
    var total5h: Int { ClaudeUsageMath.total(window5h) }
    var cost5h: Double { ClaudeUsageMath.cost(window5h) }
    var todayTotal: Int { ClaudeUsageMath.total(today) }
    var todayCost: Double { ClaudeUsageMath.cost(today) }
    var todayWeighted: Double { ClaudeUsageMath.weighted(today) }
    var contextFill: Double { contextWindow > 0 ? min(1, Double(contextUsed) / Double(contextWindow)) : 0 }

    /// Seconds until the oldest in-window request ages out of the 5h window (headroom returns).
    func headroomSeconds(now: Date = Date()) -> Double? {
        guard let oldest = oldest5h else { return nil }
        return max(0, 5 * 3600 - now.timeIntervalSince(oldest))
    }

    var topModelsToday: [(model: String, totals: TokenTotals)] {
        today.sorted { $0.value.total > $1.value.total }.map { ($0.key, $0.value) }
    }
}

/// Scans recently-modified ~/.claude/projects/**/*.jsonl, dedups streamed duplicates by
/// (requestId:message.id), and buckets token usage. Per-file parse results are cached by
/// (mtime,size) so steady-state refreshes only re-read the active session file.
final class ClaudeJSONLScanner {

    private struct MsgRecord {
        let id: String
        let ts: Date
        let model: String
        let tok: TokenTotals
    }

    private var cache: [String: (mtime: Date, size: Int, records: [MsgRecord])] = [:]
    private let projectsDir = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".claude/projects")

    private static let iso: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    private static let isoNoFrac = ISO8601DateFormatter()

    func scan(now: Date = Date(), windowDays: Int = 8) -> ClaudeScanResult {
        let cutoff = now.addingTimeInterval(-Double(windowDays) * 86_400)
        let files = candidateFiles(modifiedAfter: cutoff)

        var allRecords: [MsgRecord] = []
        var liveKeys = Set<String>()
        for url in files {
            let recs = records(for: url)
            liveKeys.insert(url.path)
            allRecords.append(contentsOf: recs)
        }
        // Drop cache entries for files no longer in range.
        cache = cache.filter { liveKeys.contains($0.key) }

        // Dedup across everything by message id.
        var result = ClaudeScanResult(generatedAt: now)
        var seen = Set<String>()
        var dayMap: [Date: [String: TokenTotals]] = [:]
        let cal = Calendar.current
        let todayStart = cal.startOfDay(for: now)
        let weekStart = cal.startOfDay(for: now.addingTimeInterval(-6 * 86_400))
        let fiveHoursAgo = now.addingTimeInterval(-5 * 3600)
        var latest: MsgRecord?

        for r in allRecords {
            if seen.contains(r.id) { continue }
            seen.insert(r.id)

            if latest == nil || r.ts > latest!.ts { latest = r }

            if r.ts >= fiveHoursAgo && r.ts <= now {
                result.window5h[r.model, default: TokenTotals()].add(r.tok)
                if result.oldest5h == nil || r.ts < result.oldest5h! { result.oldest5h = r.ts }
            }
            let day = cal.startOfDay(for: r.ts)
            if day >= weekStart {
                dayMap[day, default: [:]][r.model, default: TokenTotals()].add(r.tok)
            }
            if day == todayStart {
                result.today[r.model, default: TokenTotals()].add(r.tok)
            }
        }

        // Build 7-day series oldest→newest, filling empty days with zeros.
        var series: [DayBucket] = []
        for offset in stride(from: 6, through: 0, by: -1) {
            let day = cal.startOfDay(for: now.addingTimeInterval(-Double(offset) * 86_400))
            let pm = dayMap[day] ?? [:]
            series.append(DayBucket(date: day,
                                    tokens: ClaudeUsageMath.total(pm),
                                    weighted: ClaudeUsageMath.weighted(pm),
                                    cost: ClaudeUsageMath.cost(pm)))
        }
        result.last7Days = series

        if let latest {
            result.contextModel = latest.model
            let used = latest.tok.input + latest.tok.cacheRead + latest.tok.cacheCreation
            result.contextUsed = used
            // User override (set in 设置) wins; mirrored to UserDefaults so this off-main scan can read it.
            let override = UserDefaults.standard.integer(forKey: "claudeContextWindowOverride")
            if override > 0 {
                result.contextWindow = override
            } else {
                var window = Pricing.contextWindow(latest.model)
                // Transcripts record "claude-opus-4-8" without the [1m] suffix, so a 1M session
                // looks like 200k. But Claude auto-compacts a 200k window well before ~190k, so
                // sitting above that un-compacted means the real window is 1M.
                if window < 1_000_000 && used > 190_000 { window = 1_000_000 }
                result.contextWindow = window
            }
        }
        return result
    }

    // MARK: - File handling

    private func candidateFiles(modifiedAfter cutoff: Date) -> [URL] {
        guard let en = FileManager.default.enumerator(
            at: projectsDir,
            includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey],
            options: [.skipsHiddenFiles]) else { return [] }
        var out: [URL] = []
        for case let u as URL in en where u.pathExtension == "jsonl" {
            let v = try? u.resourceValues(forKeys: [.contentModificationDateKey])
            if let m = v?.contentModificationDate, m >= cutoff { out.append(u) }
        }
        return out
    }

    private func records(for url: URL) -> [MsgRecord] {
        let v = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey])
        let mtime = v?.contentModificationDate ?? .distantPast
        let size = v?.fileSize ?? 0
        if let c = cache[url.path], c.mtime == mtime, c.size == size {
            return c.records
        }
        let recs = parse(url)
        cache[url.path] = (mtime, size, recs)
        return recs
    }

    private func parse(_ url: URL) -> [MsgRecord] {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        var out: [MsgRecord] = []
        text.enumerateLines { line, _ in
            guard line.contains("\"usage\""), line.contains("assistant") else { return }
            guard let data = line.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let msg = obj["message"] as? [String: Any],
                  let model = msg["model"] as? String, model != "<synthetic>",
                  let usage = msg["usage"] as? [String: Any] else { return }

            let tok = TokenTotals(
                input: (usage["input_tokens"] as? Int) ?? 0,
                output: (usage["output_tokens"] as? Int) ?? 0,
                cacheCreation: (usage["cache_creation_input_tokens"] as? Int) ?? 0,
                cacheRead: (usage["cache_read_input_tokens"] as? Int) ?? 0)
            if tok.total == 0 { return }

            let req = (obj["requestId"] as? String) ?? ""
            let mid = (msg["id"] as? String) ?? UUID().uuidString
            let id = req + ":" + mid

            var ts = Date()
            if let s = obj["timestamp"] as? String {
                ts = Self.iso.date(from: s) ?? Self.isoNoFrac.date(from: s) ?? Date()
            }
            out.append(MsgRecord(id: id, ts: ts, model: model, tok: tok))
        }
        return out
    }
}
