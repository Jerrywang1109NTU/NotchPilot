import SwiftUI

/// Menu-bar dropdown: identity glance, login item, quit. Detailed configuration now lives in
/// the 刘海 panel's 设置 tab (hover the notch → 设置).
struct MenuBarContentView: View {
    @EnvironmentObject var config: AppConfig
    @EnvironmentObject var claude: ClaudeUsageStore
    @EnvironmentObject var codex: CodexUsageStore
    @EnvironmentObject var loc: LocalizationManager

    @State private var launchAtLogin = LoginItem.isEnabled

    private var version: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "0.1"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "gauge.with.dots.needle.50percent").foregroundStyle(config.accent(.claude))
                Text("NotchPilot").font(.headline)
                Spacer()
                Text("v\(version)").font(.caption2).foregroundStyle(.secondary)
            }

            Divider()

            VStack(alignment: .leading, spacing: 5) {
                row("Claude Code", claude.identity?.email ?? L("common.not_logged_in"), claude.identity?.planLabel ?? "—", config.accent(.claude), claude.authed)
                row("Codex", codex.auth?.mode ?? "—", (codex.snapshot?.plan ?? "—").capitalized, config.accent(.codex), codex.authed)
            }

            Divider()

            Toggle(L("menu.launch_at_login"), isOn: $launchAtLogin)
                .toggleStyle(.switch).controlSize(.small)
                .onChange(of: launchAtLogin) { _, on in
                    if !LoginItem.setEnabled(on) { launchAtLogin = LoginItem.isEnabled }
                }

            Button {
                (NSApp.delegate as? AppDelegate)?.openSettings()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "slider.horizontal.3").font(.system(size: 11))
                    Text(L("menu.more_settings")).font(.system(size: 11))
                    Spacer()
                }
                .foregroundStyle(.secondary)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Divider()

            Button(L("menu.quit")) {
                (NSApp.delegate as? AppDelegate)?.userWantsQuit = true
                NSApplication.shared.terminate(nil)
            }
                .keyboardShortcut("q")
        }
        .padding(12)
        .frame(width: 280)
        .onAppear { launchAtLogin = LoginItem.isEnabled }
    }

    private func row(_ title: String, _ main: String, _ badge: String, _ tint: Color, _ ok: Bool) -> some View {
        HStack(spacing: 6) {
            AuthDot(ok: ok)
            Text(title).font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary).frame(width: 72, alignment: .leading)
            Text(main).font(.system(size: 11)).foregroundStyle(.white).lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 4)
            if badge != "—" { PlanBadge(text: badge, tint: tint) }
        }
    }
}
