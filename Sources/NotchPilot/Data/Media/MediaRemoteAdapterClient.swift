import Foundation
import Darwin

/// Long-lived `/usr/bin/perl` + mediaremote-adapter stream process. The system perl carries
/// the com.apple.* entitlement that lets the bundled framework read MediaRemote on macOS 26.
final class MediaRemoteAdapterClient {

    private let perl = "/usr/bin/perl"
    private let scriptPath: String
    private let frameworkPath: String
    private var proc: Process?
    private var fetchProc: Process?
    private var buffer = Data()

    var onUpdate: ((NowPlaying) -> Void)?
    var onUnavailable: (() -> Void)?

    init?() {
        guard let res = Bundle.main.resourceURL else { return nil }
        let s = res.appendingPathComponent("MediaAdapter/mediaremote-adapter.pl")
        let f = res.appendingPathComponent("MediaAdapter/MediaRemoteAdapter.framework")
        let fm = FileManager.default
        guard fm.fileExists(atPath: s.path), fm.fileExists(atPath: f.path), fm.fileExists(atPath: perl) else { return nil }
        scriptPath = s.path
        frameworkPath = f.path
    }

    /// One-shot `get` to seed initial state (the stream only emits on *changes*, so media
    /// already playing at launch would otherwise show nothing until the next change).
    func fetchOnce() {
        if fetchProc?.isRunning == true { return }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: perl)
        p.arguments = [scriptPath, frameworkPath, "get"]
        let out = Pipe()
        p.standardOutput = out
        p.standardError = Pipe()
        fetchProc = p
        let timeout = DispatchWorkItem { [weak self, weak p] in
            guard let p, p.isRunning else { return }
            kill(p.processIdentifier, SIGKILL)
            DispatchQueue.main.async {
                if let current = self?.fetchProc, current === p { self?.fetchProc = nil }
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0, execute: timeout)
        p.terminationHandler = { [weak self, weak p] _ in
            timeout.cancel()
            let data = out.fileHandleForReading.readDataToEndOfFile()
            guard let self, let p else { return }
            DispatchQueue.main.async {
                if let current = self.fetchProc, current === p { self.fetchProc = nil }
                guard let obj = try? JSONSerialization.jsonObject(with: data),
                      let dict = obj as? [String: Any] else { return }  // `null` => nothing playing
                self.onUpdate?(Self.parse(dict))
            }
        }
        do {
            try p.run()
        } catch {
            timeout.cancel()
            fetchProc = nil
        }
    }

    func startStream() {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: perl)
        p.arguments = [scriptPath, frameworkPath, "stream", "--no-diff", "--debounce=300"]
        let out = Pipe()
        p.standardOutput = out
        p.standardError = Pipe()   // discard adapter chatter
        out.fileHandleForReading.readabilityHandler = { [weak self] h in
            let chunk = h.availableData
            guard !chunk.isEmpty else { return }
            self?.ingest(chunk)
        }
        p.terminationHandler = { [weak self] _ in
            DispatchQueue.main.async { self?.onUnavailable?() }
        }
        do { try p.run(); proc = p } catch { onUnavailable?() }
    }

    private func ingest(_ chunk: Data) {
        buffer.append(chunk)
        while let nl = buffer.firstIndex(of: 0x0a) {
            let line = buffer.subdata(in: buffer.startIndex..<nl)
            buffer.removeSubrange(buffer.startIndex...nl)
            guard !line.isEmpty,
                  let obj = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
                  (obj["type"] as? String) == "data",
                  let payload = obj["payload"] as? [String: Any] else { continue }
            let np = Self.parse(payload)
            DispatchQueue.main.async { self.onUpdate?(np) }
        }
    }

    static func parse(_ p: [String: Any]) -> NowPlaying {
        var np = NowPlaying()
        np.bundleID = p["bundleIdentifier"] as? String
        np.title = p["title"] as? String
        np.artist = p["artist"] as? String
        np.album = p["album"] as? String
        np.playing = (p["playing"] as? Bool) ?? false
        np.duration = (p["duration"] as? Double) ?? 0       // seconds
        np.elapsed = (p["elapsedTime"] as? Double) ?? 0     // seconds, as of `timestamp`
        // MediaRemote's elapsedTime is the position AS OF its last info-change event (it doesn't
        // tick live), so anchor it to the adapter's `timestamp` — then elapsedNow() extrapolates the
        // real position. Stamping Date() here instead froze the lyric/scrubber clock near the start.
        np.asOf = (p["timestamp"] as? String).flatMap(Self.parseTimestamp) ?? Date()
        np.isMusicApp = (p["isMusicApp"] as? Bool) ?? false
        if let b64 = p["artworkData"] as? String, let d = Data(base64Encoded: b64) { np.artwork = d }
        return np
    }

    /// Parse the adapter's ISO-8601 `timestamp` (with or without fractional seconds).
    private static let isoFrac: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]; return f
    }()
    private static let iso: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime]; return f
    }()
    static func parseTimestamp(_ s: String) -> Date? { isoFrac.date(from: s) ?? iso.date(from: s) }

    /// MRCommand IDs: 0 play, 1 pause, 2 togglePlayPause, 4 next, 5 prev.
    func send(_ commandID: Int) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: perl)
        p.arguments = [scriptPath, frameworkPath, "send", String(commandID)]
        try? p.run()
    }

    func stop() {
        fetchProc?.terminationHandler = nil
        fetchProc?.terminate()
        fetchProc = nil
        proc?.terminationHandler = nil
        proc?.terminate()
        proc = nil
    }
    deinit { stop() }
}
