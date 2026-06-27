import SwiftUI

/// Claude Code 控制中心: launch a new session, continue, or one-click resume any recent session
/// — grouped by project directory, read from ~/.claude/projects. Hovering a row pops a floating
/// recap "bubble" out to the RIGHT of that row (no row push-down); the bubble hosts the recap and
/// a permanent, GLOBAL delete (two-step confirm).
struct SessionControlCenter: View {
    @StateObject private var store = ClaudeSessionStore()
    @EnvironmentObject private var claude: ClaudeUsageStore
    @State private var workdir = TerminalLauncher.workdir
    @State private var hoveredId: String?       // committed row → its bubble is shown
    @State private var hoverCandidate: String?  // row under the cursor right now (pre-dwell)
    @State private var overBubble = false        // cursor is currently inside the floating bubble
    @State private var pendingDeleteId: String? // row whose delete is armed (awaiting confirm)
    @State private var closeToken = 0            // cancels a scheduled close when re-entered

    private let anim = Animation.easeOut(duration: 0.16)
    private let dwell: UInt64 = 90_000_000      // 90ms before a hover commits (kills sweep ripple)

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            actionRow
            if !cliReady { cliBanner }
            windowRow

            if store.groups.isEmpty {
                emptyState
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(store.groups) { group in
                            groupSection(group)
                        }
                    }
                    .padding(.bottom, 6)
                }
                // The recap bubble floats over the list, anchored to the hovered row — so it never
                // pushes rows around. It's clipped to the scroll viewport, which is what we want.
                .overlayPreferenceValue(RowBoundsKey.self) { anchors in
                    GeometryReader { proxy in
                        if let id = hoveredId, let anchor = anchors[id], let s = sessionFor(id) {
                            let rect = proxy[anchor]
                            recapBubble(s)
                                .frame(width: bubbleWidth)
                                .position(x: proxy.size.width - bubbleWidth / 2 - 4,
                                          y: min(max(rect.midY, 78), proxy.size.height - 78))
                                .transition(.scale(scale: 0.9, anchor: .leading).combined(with: .opacity))
                        }
                    }
                    .animation(anim, value: hoveredId)
                    .animation(anim, value: pendingDeleteId)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onAppear { store.refresh() }
    }

    private let bubbleWidth: CGFloat = 312

    private func sessionFor(_ id: String) -> SessionInfo? {
        for g in store.groups { if let s = g.sessions.first(where: { $0.id == id }) { return s } }
        return nil
    }

    // MARK: - Top actions

    private var cliReady: Bool { ClaudeCLI.isInstalled }

    private var cliBanner: some View {
        HStack(spacing: 6) {
            Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 10)).foregroundStyle(.orange)
            Text(L("session.cli_missing"))
                .font(.system(size: 9.5, weight: .medium)).foregroundStyle(.white.opacity(0.8)).lineLimit(2)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 8).padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 7).fill(Color.orange.opacity(0.12)))
    }

    private var actionRow: some View {
        HStack(spacing: 7) {
            pill("plus", L("session.new"), filled: true) { TerminalLauncher.newSession() }
                .disabled(!cliReady).opacity(cliReady ? 1 : 0.4)
            pill("arrow.uturn.left", L("session.continue")) { TerminalLauncher.continueSession() }
                .disabled(!cliReady).opacity(cliReady ? 1 : 0.4)

            Spacer(minLength: 6)

            Button { store.refresh() } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Theme.muted)
            }
            .buttonStyle(.plain)
            .help(L("session.refresh_help"))

            Button {
                if let dir = TerminalLauncher.chooseWorkdir() { workdir = dir }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "folder")
                    Text(shortDir(workdir)).lineLimit(1).truncationMode(.middle)
                }
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(Theme.muted)
            }
            .buttonStyle(.plain)
            .frame(maxWidth: 150, alignment: .trailing)
            .help(L("session.workdir_help", workdir))
        }
    }

    /// Time-window slider — show only sessions modified within the last N days (replaces the old
    /// fixed count cap that hid older sessions).
    private var windowRow: some View {
        HStack(spacing: 8) {
            Image(systemName: "calendar").font(.system(size: 9)).foregroundStyle(Theme.quiet)
            Slider(value: Binding(get: { Double(store.windowDays) },
                                  set: { store.setWindow(Int($0.rounded())) }),
                   in: 1...60, step: 1)
                .controlSize(.mini)
            Text(L("session.window_days", store.windowDays))
                .font(.system(size: 9.5, weight: .medium))
                .foregroundStyle(Theme.muted)
                .monospacedDigit()
                .frame(width: 58, alignment: .trailing)
        }
    }

    // MARK: - Groups & rows

    private func groupSection(_ group: SessionGroup) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 5) {
                Image(systemName: "folder.fill").font(.system(size: 9))
                Text(group.name).font(.system(size: 11, weight: .semibold))
                Text("\(group.sessions.count)")
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(Theme.muted)
                    .padding(.horizontal, 5).padding(.vertical, 1)
                    .background(Capsule().fill(Color.white.opacity(0.08)))
            }
            .foregroundStyle(.white.opacity(0.85))

            VStack(spacing: 4) {
                ForEach(group.sessions) { s in sessionRow(s) }
            }
        }
    }

    /// Resume on tap (whole row). Hover commits (after a short dwell) → the floating bubble appears.
    /// The row publishes its bounds via a preference so the bubble can anchor to it.
    private func sessionRow(_ s: SessionInfo) -> some View {
        let isActive = hoveredId == s.id
        // Uniform row for EVERY session (no handoff special-casing): a Claude `/resume`-style
        // entry — a ❯ marker, the title/summary, then a "time · size" meta line.
        return HStack(alignment: .top, spacing: 9) {
            Image(systemName: "chevron.right")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(isActive ? Theme.claude : Theme.claude.opacity(0.55))
                .frame(width: 12, alignment: .center)
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 3) {
                Text(s.title)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white.opacity(0.95))
                    .lineLimit(2).truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)
                HStack(spacing: 5) {
                    Text(Fmt.asOf(s.modified)).monospacedDigit()
                    metaDot
                    Text(Fmt.bytes(s.size)).monospacedDigit()
                    if s.dupePaths.count > 1 {
                        metaDot
                        Text("×\(s.dupePaths.count)").help(L("session.dupe_help", s.dupePaths.count))
                    }
                    Spacer(minLength: 0)
                }
                .font(.system(size: 9.5, weight: .medium))
                .foregroundStyle(Theme.muted)
            }
        }
        .padding(.horizontal, 11).padding(.vertical, 9)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous)
            .fill(Theme.surface.opacity(isActive ? 0.95 : 0.7)))
        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous)
            .stroke(isActive ? Theme.claude.opacity(0.35) : Color.white.opacity(0.05), lineWidth: isActive ? 1 : 0.5))
        .anchorPreference(key: RowBoundsKey.self, value: .bounds) { [s.id: $0] }
        .contentShape(RoundedRectangle(cornerRadius: 9))
        .onTapGesture { if cliReady { TerminalLauncher.resume(sessionId: s.id, cwd: s.cwd) } }
        .onHover { hovering in rowHover(s, hovering) }
        .help(L("session.resume_help", String(s.id.prefix(8)), s.cwd))
    }

    private var metaDot: some View { Text("·").foregroundStyle(Theme.quiet) }

    // MARK: - Hover bridging (row ↔ floating bubble)

    private func rowHover(_ s: SessionInfo, _ hovering: Bool) {
        if hovering {
            closeToken += 1                  // cancel a pending close (we're back over content)
            hoverCandidate = s.id
            store.loadRecap(s)               // pre-load during the dwell so the bubble has content
            let id = s.id
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: dwell)
                guard hoverCandidate == id else { return }   // cursor moved on during the dwell
                if hoveredId != id { pendingDeleteId = nil }
                hoveredId = id
            }
        } else {
            if hoverCandidate == s.id { hoverCandidate = nil }
            scheduleClose()
        }
    }

    /// Close the bubble shortly after the cursor leaves BOTH the row and the bubble — the delay lets
    /// the cursor cross the gap from the row into the floating bubble without it collapsing.
    private func scheduleClose() {
        closeToken += 1
        let tok = closeToken
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 120_000_000)
            guard closeToken == tok else { return }
            if hoverCandidate == nil, !overBubble { hoveredId = nil; pendingDeleteId = nil }
        }
    }

    // MARK: - Floating recap bubble

    private func recapBubble(_ s: SessionInfo) -> some View {
        let r = store.recaps[s.id]
        return VStack(alignment: .leading, spacing: 7) {
            if let hs = store.handoffSummaries[s.id] {
                // Handoff-backed: show the distilled 目标/进展/下一步 instead of the raw transcript recap.
                recapBlock(L("session.goal"), hs.goal.isEmpty ? hs.headline : hs.goal, color: .white.opacity(0.92))
                if !hs.status.isEmpty { recapBlock(L("session.progress"), hs.status, color: Theme.muted) }
                if !hs.next.isEmpty { recapBlock(L("session.next"), hs.next, color: Theme.muted) }
            } else if let r {
                recapBlock(L("session.about"), r.fullTitle, color: .white.opacity(0.92))
                if !r.lastUser.isEmpty { recapBlock(L("session.last_question"), r.lastUser, color: Theme.muted) }
                if !r.lastAssistant.isEmpty { recapBlock(L("session.last_reply"), r.lastAssistant, color: Theme.muted) }
            } else {
                Text(L("session.reading_summary")).font(.system(size: 10)).foregroundStyle(Theme.muted)
            }

            HStack(spacing: 8) {
                let dir = URL(fileURLWithPath: s.cwd).lastPathComponent
                Image(systemName: "clock").font(.system(size: 8)).foregroundStyle(Theme.muted)
                Text(Fmt.asOf(s.modified)).font(.system(size: 9)).monospacedDigit().foregroundStyle(Theme.muted)
                Text(dir.isEmpty ? s.cwd : dir).font(.system(size: 9)).foregroundStyle(Theme.muted).lineLimit(1)
                Spacer(minLength: 6)
                deleteControl(s)
            }
            .padding(.top, 1)
        }
        .padding(.horizontal, 12).padding(.vertical, 11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Theme.surfaceRaised))
        .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(.black.opacity(0.35)))
        .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).stroke(Theme.claude.opacity(0.28), lineWidth: 0.75))
        .shadow(color: .black.opacity(0.5), radius: 14, x: 0, y: 6)
        .onHover { hovering in
            overBubble = hovering
            if hovering { closeToken += 1 } else { scheduleClose() }
        }
    }

    private func recapBlock(_ label: String, _ text: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label).font(.system(size: 8, weight: .semibold)).foregroundStyle(Theme.claude.opacity(0.8))
            Text(text).font(.system(size: 10)).foregroundStyle(color).lineLimit(3)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Delete (two-step confirm; permanent)

    @ViewBuilder
    private func deleteControl(_ s: SessionInfo) -> some View {
        if pendingDeleteId == s.id {
            HStack(spacing: 6) {
                Button { pendingDeleteId = nil } label: {
                    Text(L("common.cancel")).font(.system(size: 9, weight: .medium)).foregroundStyle(Theme.muted)
                }.buttonStyle(.plain)
                Button {
                    store.delete(s)
                    pendingDeleteId = nil
                    hoveredId = nil
                } label: {
                    Text(s.dupePaths.count > 1 ? L("session.delete_n", s.dupePaths.count) : L("session.confirm_delete"))
                        .font(.system(size: 9, weight: .semibold)).foregroundStyle(.white)
                        .padding(.horizontal, 7).padding(.vertical, 3)
                        .background(Capsule().fill(Color.red.opacity(0.85)))
                }.buttonStyle(.plain)
            }
        } else {
            Button { pendingDeleteId = s.id } label: {
                HStack(spacing: 3) {
                    Image(systemName: "trash").font(.system(size: 9))
                    Text(L("common.delete")).font(.system(size: 9, weight: .medium))
                }
                .foregroundStyle(Color.red.opacity(0.85))
                .padding(.horizontal, 6).padding(.vertical, 3)
                .background(Capsule().fill(Color.red.opacity(0.12)))
            }
            .buttonStyle(.plain)
            .help(L("session.delete_help"))
        }
    }

    // MARK: - Bits

    private func pill(_ icon: String, _ title: String, filled: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: icon).font(.system(size: 9, weight: .semibold))
                Text(title).font(.system(size: 10, weight: .semibold))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 9).padding(.vertical, 4)
            .background(Capsule().fill(Theme.claude.opacity(filled ? 0.30 : 0.16)))
            .overlay(Capsule().stroke(Theme.claude.opacity(0.32), lineWidth: 0.5))
        }
        .buttonStyle(.plain)
    }

    private var emptyState: some View {
        VStack(spacing: 6) {
            if !claude.authed {
                // Not the same as "no sessions": the user just hasn't signed into Claude Code yet.
                Text(L("session.not_logged_in_title")).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
                Text(L("session.not_logged_in_hint"))
                    .font(.system(size: 10)).foregroundStyle(Theme.muted).multilineTextAlignment(.center)
            } else {
                Text(L("session.no_recent")).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
                Text(L("session.no_recent_hint"))
                    .font(.system(size: 10)).foregroundStyle(Theme.muted)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func shortDir(_ path: String) -> String {
        let url = URL(fileURLWithPath: path)
        let parent = url.deletingLastPathComponent().lastPathComponent
        return parent.isEmpty ? url.lastPathComponent : "\(parent)/\(url.lastPathComponent)"
    }
}

/// Per-row bounds, keyed by session id, so the floating recap bubble can anchor to the hovered row.
private struct RowBoundsKey: PreferenceKey {
    static let defaultValue: [String: Anchor<CGRect>] = [:]
    static func reduce(value: inout [String: Anchor<CGRect>], nextValue: () -> [String: Anchor<CGRect>]) {
        value.merge(nextValue()) { _, new in new }
    }
}
