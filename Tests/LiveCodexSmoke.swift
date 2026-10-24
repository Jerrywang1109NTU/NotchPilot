import Foundation

// This executable does not load AppDelegate, create windows, or use the installed app's defaults.
enum GenScratch {
    static let dir = FileManager.default.temporaryDirectory
        .appendingPathComponent("notchpilot-live-smoke-\(UUID().uuidString)", isDirectory: true)
    static func deleteTranscript(sessionID: String) {}
}

@main
struct LiveCodexSmoke {
    @MainActor
    static func main() async throws {
        guard CodexCLI.isInstalled else { throw SmokeError.failed("Codex CLI not found") }
        let suite = "com.notchpilot.live-smoke.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: GenScratch.dir)
        }
        try FileManager.default.createDirectory(at: GenScratch.dir, withIntermediateDirectories: true)
        let center = AutomationCenter(defaults: defaults)
        center.selectGenerator(.codex)
        center.startNew()
        center.intent = "Create a harmless macOS zsh automation that only prints hello. Do not inspect files, use tools, or run the script. Return the complete automation draft with a valid SF Symbol."
        center.send()
        let deadline = Date().addingTimeInterval(190)
        while center.phase == .generating && Date() < deadline {
            try await Task.sleep(nanoseconds: 100_000_000)
        }
        guard center.phase == .idle, let draft = center.latestDraft,
              center.messages.last?.failed == false else {
            center.cancel()
            throw SmokeError.failed(center.messages.last?.text ?? "Generation did not complete")
        }
        guard !NotchAutomation.isDangerous(draft.script) else { throw SmokeError.failed("Unsafe draft") }
        let data = try JSONEncoder().encode(draft.asButton())
        let roundTrip = try JSONDecoder().decode(AutomationButton.self, from: data)
        guard roundTrip.script == draft.script else { throw SmokeError.failed("Draft persistence mismatch") }
        let result = URL(fileURLWithPath: CommandLine.arguments[1])
        try data.write(to: result, options: .atomic)
        print("PASS: actual Codex CLI -> AutomationCenter -> draft -> button JSON round-trip")
        print("Generated script was NOT executed. Result: \(result.path)")
    }

    enum SmokeError: Error { case failed(String) }
}
