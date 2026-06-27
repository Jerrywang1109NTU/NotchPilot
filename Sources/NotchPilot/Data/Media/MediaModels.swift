import Foundation

enum MediaSource: String {
    case none, adapter, keysOnly
    var label: String {
        switch self {
        case .none: return L("source.none")
        case .adapter: return "adapter"
        case .keysOnly: return L("source.media_keys")
        }
    }
}

struct NowPlaying: Equatable {
    var bundleID: String?
    var title: String?
    var artist: String?
    var album: String?
    var playing: Bool = false
    var duration: Double = 0        // seconds
    var elapsed: Double = 0         // seconds at `asOf`
    var asOf: Date = .distantPast   // when elapsed was sampled
    var artwork: Data?
    var isMusicApp: Bool = false

    var hasContent: Bool { (title?.isEmpty == false) || (artist?.isEmpty == false) }

    /// Live-extrapolated elapsed seconds for a moving scrubber.
    func elapsedNow(_ now: Date = Date()) -> Double {
        guard playing, duration > 0 else { return min(elapsed, duration > 0 ? duration : elapsed) }
        return min(duration, elapsed + now.timeIntervalSince(asOf))
    }

    /// Elapsed clock used for LYRIC positioning only. The adapter samples `elapsed` a touch late
    /// (stream debounce + perl round-trip) and the scroll/sweep animations add visual lag, so the
    /// lyrics otherwise read ~1s behind the vocal. Lead the lyric clock to compensate. (The scrubber
    /// keeps using elapsedNow so the displayed time still matches Apple Music exactly.)
    static let lyricLead: Double = 0.4
    func lyricElapsed(_ now: Date = Date()) -> Double { elapsedNow(now) + Self.lyricLead }
    var progress: Double {
        guard duration > 0 else { return 0 }
        return min(1, max(0, elapsedNow() / duration))
    }
}
