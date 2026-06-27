import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {

    let config = AppConfig()
    let ui = UIState()
    let entitlements = Entitlements()
    let automations = AutomationCenter()
    let claude = ClaudeUsageStore()
    let codex = CodexUsageStore()
    let media = MediaStore()
    let shelf = FileShelfStore()
    let weather = WeatherStore()

    private var coordinator: RefreshCoordinator?
    private var windowController: NotchWindowController?
    private var hover: HoverController?
    /// Tiny transparent window over the notch that receives file drags (the main panel is click-through).
    private var dropCatcher: DropCatcher?

    /// Set true only for an explicit user quit (menu-bar "退出" button), so the veto below lets it through.
    var userWantsQuit = false

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    /// Open the notch panel straight to the 设置 tab (wired from the menu-bar dropdown's 更多设置).
    func openSettings() {
        UserDefaults.standard.set(PanelTab.settings.rawValue, forKey: "panelTab")
        hover?.openFull()
    }

    /// MenuBarExtra quits the whole app when its status item can't be placed in a FULL menu bar
    /// (the system sends the status-item scene a "delete" action → `NSApplication.terminate:`).
    /// On a notched Mac with many menu-bar items that's fatal. The notch panel is the real UI, so
    /// VETO that spurious terminate — but still honor an explicit user quit and a logout/shutdown
    /// (which arrives as a `kAEQuitApplication` Apple event, FourCharCodes 'aevt'/'quit').
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if userWantsQuit { return .terminateNow }
        if let ev = NSAppleEventManager.shared().currentAppleEvent,
           ev.eventClass == 0x61657674 /* 'aevt' */, ev.eventID == 0x71756974 /* 'quit' */ {
            return .terminateNow
        }
        return .terminateCancel
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Belt-and-suspenders with LSUIElement: never show a Dock icon.
        NSApp.setActivationPolicy(.accessory)

        let controller = NotchWindowController(config: config)
        let hover = HoverController(controller)
        let coordinator = RefreshCoordinator(claude: claude, codex: codex, media: media, config: config)
        hover.onStateChange = { [weak coordinator, media] s in
            let open = s != .collapsed
            coordinator?.setOpen(open)
            media.setPanelOpen(open)
        }

        // Clamp the panel's interactive region (for the OPEN states) to the visible silhouette, so the
        // transparent corners/margins don't capture clicks. Collapsed is nil: the panel is fully
        // click-through then (`ignoresMouseEvents = true`), so it never blocks the screen.
        controller.hostingView.silhouette = { [weak hover, weak config] in
            guard let hover, let config else { return nil }
            switch hover.state {
            case .collapsed: return nil
            case .expanded:  return (config.expandSize, config.expandShape)
            case .full:      return (config.openSize, config.openShape)
            }
        }

        controller.host(
            NotchRootView()
                .environmentObject(hover)
                .environmentObject(config)
                .environmentObject(ui)
                .environmentObject(entitlements)
                .environmentObject(controller.metrics)
                .environmentObject(claude)
                .environmentObject(codex)
                .environmentObject(media)
                .environmentObject(shelf)
                .environmentObject(weather)
                .environmentObject(automations)
                .environmentObject(LocalizationManager.shared)
        )
        coordinator.start()
        media.start()
        weather.start()

        self.windowController = controller
        self.hover = hover
        self.coordinator = coordinator

        // Tiny window over the notch that catches clicks + file drags (the main panel is click-through
        // except when fully open, so it can't catch them itself). A click opens the panel; a drop adds
        // the files to the shelf and opens the 文件 tray.
        self.dropCatcher = DropCatcher(
            layout: controller.layout,
            sideZone: config.sideZone,
            onClick: { [weak hover] in hover?.openFull() },
            onDrop: { [weak self] urls in
                guard let self else { return }
                DispatchQueue.main.async { self.shelf.add(urls: urls) }
                UserDefaults.standard.set(PanelTab.files.rawValue, forKey: "panelTab")
                self.hover?.openForDrop()
            })

        #if DEBUG
        DispatchQueue.main.asyncAfter(deadline: .now() + 4.0) { [weak self] in self?.debugDump() }
        if ProcessInfo.processInfo.environment["NOTCHPILOT_FORCEOPEN"] == "1" {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak hover] in hover?.forceOpen() }
        }
        if ProcessInfo.processInfo.environment["NOTCHPILOT_TESTOPEN"] == "1" {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak hover] in hover?.testOpen() }
        }
        if ProcessInfo.processInfo.environment["NOTCHPILOT_FORCEEXPAND"] == "1" {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak hover] in hover?.forceExpand() }
        }
        #endif
    }

    #if DEBUG
    private func debugDump() {
        var L: [String] = ["================ NotchPilot M2 data verify ================"]
        if let wc = windowController {
            L.append("[Win] panelFrame=\(NSStringFromRect(wc.panel.frame)) visible=\(wc.panel.isVisible) onActiveSpace=\(wc.panel.isOnActiveSpace) level=\(wc.panel.level.rawValue) alpha=\(wc.panel.alphaValue)")
            L.append("[Win] hasNotch=\(wc.layout.hasNotch) notchW=\(wc.layout.notchWidth) notchH=\(wc.layout.notchHeight) centerX=\(wc.layout.centerX) topY=\(wc.layout.topY)")
            L.append("[Win] screen.frame=\(NSStringFromRect(wc.layout.screen.frame)) safeTop=\(wc.layout.screen.safeAreaInsets.top) backingScale=\(wc.layout.screen.backingScaleFactor)")
            L.append("[Win] isOpen=\(hover?.isOpen ?? false)")
        }
        if let id = claude.identity {
            L.append("[Claude] authed=\(id.authed) email=\(id.email ?? "—") plan=\(id.planLabel) org=\(id.organizationName ?? "—")")
        }
        if let life = claude.lifetime {
            L.append("[Claude] lifetime sessions=\(life.totalSessions) msgs=\(life.totalMessages) tokens=\(Fmt.tokens(life.lifetimeTokens)) costEq=\(Fmt.usd(life.lifetimeCostEquivalent)) asOf=\(life.lastComputedDate ?? "—")")
        }
        if let s = claude.scan {
            L.append("[Claude] today total=\(Fmt.tokens(s.todayTotal)) cost=\(Fmt.usd(s.todayCost)) | 5h weighted=\(Fmt.tokens(s.weighted5h)) total=\(Fmt.tokens(s.total5h)) fill=\(Fmt.pct(claude.fiveHourFill))")
            L.append("[Claude] context model=\(s.contextModel ?? "—") used=\(Fmt.tokens(s.contextUsed))/\(Fmt.tokens(s.contextWindow)) fill=\(Fmt.pct(s.contextFill))")
            L.append("[Claude] 7d tokens: " + s.last7Days.map { Fmt.tokens($0.tokens) }.joined(separator: " "))
            for (m, t) in s.topModelsToday {
                L.append("    today \(Pricing.shortModel(m)): in=\(t.input) out=\(t.output) cacheW=\(t.cacheCreation) cacheR=\(t.cacheRead)")
            }
        }
        L.append("[Media] source=\(media.source.label) hasContent=\(media.hasContent) playing=\(media.now.playing) title=\(media.now.title ?? "—") artist=\(media.now.artist ?? "—") art=\(media.now.artwork?.count ?? 0)B")
        if let a = codex.auth {
            L.append("[Codex] authed=\(a.authed) mode=\(a.mode) account=\(a.accountId ?? "—")")
        }
        if let s = codex.snapshot {
            L.append("[Codex] model=\(s.modelName) sessionTotal=\(Fmt.tokens(s.total.total)) ctxUsed=\(Fmt.tokens(s.contextUsed)) ctxFill=\(Fmt.pct(s.contextFill)) plan=\(s.plan ?? "—")")
            if let p = s.primary { L.append("[Codex] \(p.label): \(Fmt.pctRaw(p.usedPercent)) resets in \(Fmt.countdown(to: p.resetDate))") }
            if let sec = s.secondary { L.append("[Codex] \(sec.label): \(Fmt.pctRaw(sec.usedPercent)) resets in \(Fmt.countdown(to: sec.resetDate))") }
        } else {
            L.append("[Codex] no snapshot (no rollout token_count found)")
        }
        L.append("==========================================================")
        let text = L.joined(separator: "\n")
        print(text); fflush(stdout)
        try? text.write(toFile: "/tmp/notchpilot_m2.txt", atomically: true, encoding: .utf8)
    }
    #endif
}
