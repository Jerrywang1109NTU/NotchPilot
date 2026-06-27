import SwiftUI

@main
struct NotchPilotApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        MenuBarExtra {
            MenuBarContentView()
                .environmentObject(appDelegate.config)
                .environmentObject(appDelegate.claude)
                .environmentObject(appDelegate.codex)
                .environmentObject(appDelegate.media)
                .environmentObject(LocalizationManager.shared)
        } label: {
            Image("MenuBarIcon")
                .renderingMode(.template)
                .accessibilityLabel("NotchPilot")
        }
        .menuBarExtraStyle(.window)
    }
}
