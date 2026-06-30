import SwiftUI

/// Collapsed-pill CONTENT (the dark backdrop is drawn by `NotchRootView`). The two widened
/// sides flank the camera:
///   Playing music → album art (left) + waveform (right)
///   Otherwise     → the first two enabled providers' quotas (left / right)
///
/// On HOVER (`.expanded`) the pill grows a little taller and reveals a second row BELOW the notch
/// (NotchNook-style): music → a scrolling title — artist marquee; otherwise → each provider's 5h
/// refresh clock (e.g. "5h 21:30"). The top row is unchanged; only the reveal row appears.
struct ClosedPillView: View {
    @EnvironmentObject var claude: ClaudeUsageStore
    @EnvironmentObject var codex: CodexUsageStore
    @EnvironmentObject var media: MediaStore
    @EnvironmentObject var config: AppConfig
    @EnvironmentObject var entitlements: Entitlements
    @EnvironmentObject var metrics: NotchMetrics
    @EnvironmentObject var hover: HoverController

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

    /// A specific side-zone icon is hovered → reveal just that icon's detail under the notch.
    private var revealing: Bool { hover.state == .expanded && hover.hoveredZone != .none }

    var body: some View {
        VStack(spacing: 0) {
            pillRow
                .frame(height: metrics.notchHeight)
            if revealing {
                revealRow
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 12)
                    .padding(.top, 2)
                    .transition(.opacity)
            }
        }
        // Top-align so the content stays pinned under the notch and the hover backdrop grows below it.
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(.easeInOut(duration: 0.22), value: media.isPlaying)
        .animation(.easeInOut(duration: 0.2), value: revealing)
        .animation(.easeInOut(duration: 0.15), value: hover.hoveredZone)
    }

    /// The always-present pill row: album-art/quota (left) · notch gap · waveform/quota (right).
    private var pillRow: some View {
        HStack(spacing: 0) {
            leftContent
                .frame(width: config.sideZone)
                .offset(x: 7)               // nudge toward the notch center
            Spacer(minLength: 0)            // physical-notch gap
            rightContent
                .frame(width: config.sideZone)
                .offset(x: -7)              // nudge toward the notch center
        }
    }

    // MARK: Per-icon hover reveal — ONLY the hovered icon's detail (no dot, no provider name)

    @ViewBuilder private var revealRow: some View {
        switch hover.hoveredZone {
        case .left:  detail(forSide: leftProvider)
        case .right: detail(forSide: rightProvider)
        case .none:  EmptyView()
        }
    }

    /// The detail for one hovered side: the playing song's name (while music plays), else that side's
    /// provider 5h refresh time in grey.
    @ViewBuilder private func detail(forSide provider: ProviderKind?) -> some View {
        if media.isPlaying {
            songName
        } else if let p = provider {
            refreshTime(p)
        } else {
            EmptyView()
        }
    }

    /// The playing track, centered under the notch: "Title — Artist" on top, album beneath in a quieter
    /// tone (iOS-26 label hierarchy). Each line scrolls only if it overflows.
    private var songName: some View {
        let head = [media.now.title ?? "", media.now.artist ?? ""].filter { !$0.isEmpty }.joined(separator: "  —  ")
        let album = media.now.album ?? ""
        return VStack(spacing: 1.5) {
            MarqueeText(text: head, font: .system(size: 11.5, weight: .medium),
                        color: .white.opacity(0.92), centered: true)
                .frame(height: 15)
            if !album.isEmpty {
                MarqueeText(text: album, font: .system(size: 9, weight: .regular),
                            color: .white.opacity(0.4), centered: true)
                    .frame(height: 11)
            }
        }
        .frame(maxWidth: .infinity)
    }

    /// A provider's 5h refresh clock in grey (NotchNook-style), e.g. "5h 21:30" / "5h ~14:05" / "5h —".
    /// A leading "~" marks an estimate (Claude's scan-based fallback when the statusline is stale).
    private func refreshTime(_ p: ProviderKind) -> some View {
        let est = (p == .claude) && claude.fiveHourResetIsEstimate
        let clock = Fmt.resetClock(fiveHourReset(p)).map { (est ? "~" : "") + $0 } ?? "—"
        return Text("5h  \(clock)")
            .font(.system(size: 11, weight: .medium, design: .rounded))
            .foregroundStyle(.white.opacity(0.6))      // iOS-26 secondary-label feel
            .monospacedDigit()
            .lineLimit(1)
            .frame(maxWidth: .infinity)
            .padding(.top, 4)                           // nudge the refresh time down 4pt
    }

    private func fiveHourReset(_ p: ProviderKind) -> Date? {
        switch p {
        case .claude: return claude.fiveHourReset
        case .codex:  return codex.snapshot?.primary?.resetDate
        }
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
