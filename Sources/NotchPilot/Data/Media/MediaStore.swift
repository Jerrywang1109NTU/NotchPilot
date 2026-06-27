import AppKit
import Combine
import Foundation
import SwiftUI

/// Observable now-playing READ state (album art + playing flag for the collapsed-pill glance). The
/// MediaRemote adapter sees every system media
/// session, including browser tabs; this store deliberately accepts only real music apps so a web
/// video cannot take over the notch music plugin.
@MainActor
final class MediaStore: ObservableObject {

    @Published private(set) var now = NowPlaying() { didSet { updateArtworkColor() } }
    @Published private(set) var source: MediaSource = .none
    /// Vivid dominant color of the current artwork — tints the spectrum bars (Dynamic-Island look).
    @Published private(set) var artworkColor: Color = Color(white: 0.82)
    private var artworkColorKey = ""
    /// Whether the notch panel is open (set from the hover controller). The 5s playback-sync timer
    /// only polls while COLLAPSED; RefreshCoordinator already polls while open, so this avoids two
    /// timers issuing overlapping adapter fetches.
    var isPanelOpen = false
    func setPanelOpen(_ open: Bool) { isPanelOpen = open }

    var isSupportedMusicSource: Bool { Self.isSupportedMusicBundle(now.bundleID) }

    private var client: MediaRemoteAdapterClient?
    private var syncTimer: Timer?

    private static let supportedMusicBundles: Set<String> = [
        "com.apple.Music",
        "com.spotify.client",
    ]

    func start() {
        guard let c = MediaRemoteAdapterClient() else {
            source = .keysOnly
            return
        }
        c.onUpdate = { [weak self] np in self?.applyAdapterUpdate(np) }
        c.onUnavailable = { [weak self] in self?.source = .keysOnly }
        client = c
        c.fetchOnce()      // seed current state immediately
        c.startStream()    // then live updates on change
        source = .adapter
        startPlaybackSync()
    }

    /// While a track is *playing*, re-seed elapsed every 5s. The adapter stream only emits on
    /// change, so without this the scrubber + lyric position would drift (and the collapsed lyric
    /// strip, which doesn't ride the open-panel refresh, would only re-sync every ~2 min). Cheap:
    /// it spawns the adapter `get` only when something is actually playing.
    private func startPlaybackSync() {
        syncTimer?.invalidate()
        let t = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.now.playing, !self.isPanelOpen else { return }
                self.poll()
            }
        }
        RunLoop.main.add(t, forMode: .common)
        syncTimer = t
    }

    /// Re-seed from a fresh `get` (used by the refresh timer to catch missed elapsed/seek drift).
    func poll() { client?.fetchOnce() }

    /// A track is loaded (even if paused).
    var hasContent: Bool { source == .adapter && now.hasContent && isSupportedMusicSource }
    /// Actively playing (drives the closed-pill music view + waveform).
    var isPlaying: Bool { hasContent && now.playing }

    private func applyAdapterUpdate(_ np: NowPlaying) {
        if !np.hasContent {
            now = np
            return
        }
        guard Self.isSupportedMusicBundle(np.bundleID) else {
            // Ignore browser/video sessions. Keep the last music app state so the controls still
            // target Music/Spotify instead of being stolen by the most recent web media session.
            refreshAppleMusicSnapshot()
            return
        }
        now = np
    }

    private func refreshAppleMusicSnapshot() {
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let script = """
            tell application "System Events"
                if not (exists process "Music") then return ""
            end tell
            tell application "Music"
                try
                    if player state is stopped then return ""
                    set sep to ASCII character 31
                    set tr to current track
                    return (name of tr as text) & sep & (artist of tr as text) & sep & (album of tr as text) & sep & (duration of tr as text) & sep & (player position as text) & sep & ((player state is playing) as text)
                on error
                    return ""
                end try
            end tell
            """
            let raw = Self.runOSACapture(script).trimmingCharacters(in: .whitespacesAndNewlines)
            let parts = raw.split(separator: "\u{1F}", omittingEmptySubsequences: false).map(String.init)
            guard parts.count == 6 else { return }

            var np = NowPlaying()
            np.bundleID = "com.apple.Music"
            np.title = parts[0]
            np.artist = parts[1]
            np.album = parts[2]
            np.duration = Double(parts[3]) ?? 0
            np.elapsed = Double(parts[4]) ?? 0
            np.playing = parts[5] == "true"
            np.asOf = Date()
            np.isMusicApp = true

            DispatchQueue.main.async {
                guard let self else { return }
                if self.now.title == np.title, self.now.artist == np.artist {
                    np.artwork = self.now.artwork
                }
                self.now = np
            }
        }
    }

    private static func isSupportedMusicBundle(_ bundleID: String?) -> Bool {
        guard let bundleID else { return false }
        return supportedMusicBundles.contains(bundleID)
    }

    // MARK: - Artwork dominant color

    /// Recompute the artwork accent only when the track/artwork actually changes (cheap key).
    private func updateArtworkColor() {
        let key = "\(now.title ?? "")|\(now.artist ?? "")|\(now.artwork?.count ?? 0)"
        guard key != artworkColorKey else { return }
        artworkColorKey = key
        guard let data = now.artwork, !data.isEmpty else { artworkColor = Color(white: 0.82); return }
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let c = Self.dominantColor(from: data)
            DispatchQueue.main.async { self?.artworkColor = c }
        }
    }

    /// Pick a vivid representative color from the artwork (most saturated×bright pixel of a
    /// downscaled copy, falling back to the average for muted covers).
    nonisolated static func dominantColor(from data: Data) -> Color {
        guard let img = NSImage(data: data),
              let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return Color(white: 0.82) }
        let w = 24, h = 24
        var px = [UInt8](repeating: 0, count: w * h * 4)
        guard let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return Color(white: 0.82) }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        var bestScore = -1.0, br = 0.8, bg = 0.8, bb = 0.8
        var sr = 0.0, sg = 0.0, sb = 0.0, n = 0.0
        for i in stride(from: 0, to: px.count, by: 4) {
            let r = Double(px[i]) / 255, g = Double(px[i + 1]) / 255, b = Double(px[i + 2]) / 255
            let mx = max(r, g, b), mn = min(r, g, b)
            let v = mx, s = mx > 0 ? (mx - mn) / mx : 0
            sr += r; sg += g; sb += b; n += 1
            let score = s * v
            if v > 0.18, score > bestScore { bestScore = score; br = r; bg = g; bb = b }
        }
        if bestScore < 0.10, n > 0 { br = sr / n; bg = sg / n; bb = sb / n }   // muted cover → average
        return vivid(br, bg, bb)
    }

    nonisolated static func vivid(_ r: Double, _ g: Double, _ b: Double) -> Color {
        var h: CGFloat = 0, s: CGFloat = 0, v: CGFloat = 0
        NSColor(srgbRed: CGFloat(r), green: CGFloat(g), blue: CGFloat(b), alpha: 1)
            .usingColorSpace(.sRGB)?.getHue(&h, saturation: &s, brightness: &v, alpha: nil)
        s = min(1, s * 1.2 + 0.12)
        v = min(1, max(v, 0.62))
        return Color(hue: Double(h), saturation: Double(s), brightness: Double(v))
    }

    nonisolated private static func runOSACapture(_ script: String) -> String {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        p.arguments = ["-e", script]
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = Pipe()
        do { try p.run() } catch { return "" }
        p.waitUntilExit()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        return String(data: data, encoding: .utf8) ?? ""
    }
}
