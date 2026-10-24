import Foundation

// Test doubles keep the production generator/state machine away from real CLIs and app data.
enum ClaudeCLI {
    static var path: String?
    static func resolve() -> String? { path }
    static var isInstalled: Bool { path != nil }
}

enum CodexCLI {
    static var path: String?
    static func resolve() -> String? { path }
    static var isInstalled: Bool { path != nil }
}

enum GenScratch {
    static let dir = FileManager.default.temporaryDirectory
        .appendingPathComponent("notchpilot-tests-\(UUID().uuidString)", isDirectory: true)
    static var deletedSessions: [String] = []
    static func deleteTranscript(sessionID: String) { deletedSessions.append(sessionID) }
}

enum PanelTab { case dashboard, sessions, files, settings }
