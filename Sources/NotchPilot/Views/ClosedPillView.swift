import SwiftUI

/// Collapsed-pill CONTENT (the dark backdrop is drawn by `NotchRootView`). The two widened
/// sides flank the camera:
///   Playing music → album art (left) + waveform (right)
///   Otherwise     → the first two enabled providers' quotas (left / right)
/// This view is IDENTICAL in the collapsed and hover (`.expanded`) states — same text, sizes and
/// layout. Hover does NOT change the content; it only grows the dark backdrop a little (see
/// `NotchRootView`). The content is top-aligned so the extra backdrop appears as a black border
/// around/below the unchanged pill.
struct ClosedPillView: View {
    @EnvironmentObject var claude: ClaudeUsageStore
    @EnvironmentObject var codex: CodexUsageStore
    @EnvironmentObject var media: MediaStore
    @EnvironmentObject var config: AppConfig
    @EnvironmentObject var entitlements: Entitlements
    @EnvironmentObject var metrics: NotchMetrics

    private func authed(_ p: ProviderKind) -> Bool {
        switch p { case .claude: return claude.authed; case .codex: return codex.authed }
    }

    /// Providers eligible for the collapsed-pill quota glance: only the enabled providers that are
    /// actually signed in, and only when Pro is unlocked. Free tier → empty (nothing in the pill);
    /// a provider with no account → no dot for it.
    private var glanceProviders: [ProviderKind] {
        guard entitlements.isPro else { return [] }
        return config.enabledProviders.filter(authed)
    }
    private var leftProvider: ProviderKind? { glanceProviders.first }
    private var rightProvider: ProviderKind? {
        glanceProviders.count > 1 ? glanceProviders[1] : nil
    }

    var body: some View {
        HStack(spacing: 0) {
            leftContent
                .frame(width: config.sideZone)
                .offset(x: 7)               // nudge toward the notch center
            Spacer(minLength: 0)            // physical-notch gap
            rightContent
                .frame(width: config.sideZone)
                .offset(x: -7)              // nudge toward the notch center
        }
        // Top-align so the content stays pinned under the notch and the hover backdrop grows below it.
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(.easeInOut(duration: 0.22), value: media.isPlaying)
    }

    @ViewBuilder private var leftContent: some View {
        if media.isPlaying {
            band(artworkThumb)
        } else if let p = leftProvider {
            quota(p)
        } else {
            Color.clear
        }
    }

    @ViewBuilder private var rightContent: some View {
        if media.isPlaying {
            band(WaveformBars(playing: true, color: media.artworkColor, bars: 5, maxHeight: 15, barWidth: 2.2, spacing: 1.6))
        } else if let p = rightProvider {
            quota(p)
        } else {
            Color.clear
        }
    }

    /// Pin `content` in the fixed collapsed-height band, centered in its side zone.
    private func band<C: View>(_ content: C) -> some View {
        content
            .frame(height: metrics.notchHeight)
            .frame(maxWidth: .infinity)
    }

    private func fill(_ p: ProviderKind) -> Double {
        switch p {
        case .claude: return claude.fiveHourFill
        case .codex:  return codex.fiveHourFill
        }
    }

    private var artworkThumb: some View {
        Group {
            if let d = media.now.artwork, let img = NSImage(data: d) {
                Image(nsImage: img).resizable().aspectRatio(contentMode: .fill)
            } else {
                ZStack { Rectangle().fill(.white.opacity(0.12)); Image(systemName: "music.note").font(.system(size: 9)).foregroundStyle(.white) }
            }
        }
        .frame(width: 20, height: 20)
        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
    }

    private func quota(_ p: ProviderKind) -> some View {
        let f = fill(p)
        let color = config.accent(p)   // brand color per provider, not severity
        return band(
            HStack(spacing: 4) {
                Circle().fill(color).frame(width: 6, height: 6).shadow(color: color.opacity(0.6), radius: 2)
                Text(Fmt.pct(f))
                    .font(.system(size: 9, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.9))
            }
        )
    }
}
