import Foundation

@main
struct AutomationRegressionTests {
    @MainActor
    static func main() async throws {
        let binary = CommandLine.arguments[1]
        let suite = "com.notchpilot.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: GenScratch.dir)
        }
        try FileManager.default.createDirectory(at: GenScratch.dir, withIntermediateDirectories: true)
        ClaudeCLI.path = nil
        CodexCLI.path = binary
        defaults.set("claude", forKey: "notchpilot.automation.generator")
        let center = AutomationCenter(defaults: defaults)
        check(center.generator == .codex, "missing Claude falls back to Codex")
        center.selectGenerator(.claude)
        check(center.generator == .codex, "unavailable provider cannot be selected")
        ClaudeCLI.path = binary
        center.selectGenerator(.claude)
        check(defaults.string(forKey: "notchpilot.automation.generator") == "claude", "provider choice is persisted")
        check(AutomationCenter(defaults: defaults).generator == .claude, "installed saved provider is retained")

        center.selectGenerator(.codex)
        center.startNew()
        center.intent = "TEST:WARNING"
        center.send()
        center.selectGenerator(.claude)
        check(center.generator == .codex, "provider cannot change mid-generation")
        try await waitForIdle(center)
        check(center.latestDraft?.name == "WARNING" && !center.messages.last!.failed, "Codex result survives stderr warnings")
        check(!center.messages.last!.text.contains("plugin icon noise") && !center.messages.last!.text.contains("\"script\""), "warnings and raw JSON stay out of chat")
        let request = try readRequest()
        let args = request["arguments"] as! [String]
        let prompt = request["prompt"] as! String
        check(["--ephemeral", "--ignore-user-config", "--ignore-rules", "read-only", "--output-schema", "--json"].allSatisfy(args.contains), "Codex generation retains isolation and structured output flags")
        check(prompt.contains(NotchAutomation.systemPrompt), "Codex receives the full automation contract")
        let schema = args[args.firstIndex(of: "--output-schema")! + 1]
        check(!FileManager.default.fileExists(atPath: schema), "temporary output files are cleaned")

        center.intent = "TEST:FENCED"
        center.send()
        try await waitForIdle(center)
        check(center.latestDraft?.name == "FENCED", "fenced JSON parses")
        check((try readRequest()["prompt"] as! String).contains("printf '%s"), "refinement receives the previous script")
        let button = center.latestDraft!.asButton()
        var config = ConfigData()
        config.automations = [button]
        let decoded = try JSONDecoder().decode(ConfigData.self, from: JSONEncoder().encode(config))
        check(decoded.automations == [button], "generated button survives existing config round-trip")
        let legacy = try JSONDecoder().decode(ConfigData.self, from: Data("{}".utf8))
        check(legacy.openWidth == 680 && legacy.openHeight == 420 && legacy.automations.isEmpty, "legacy config retains existing UI defaults")
        center.clearAfterSave()
        check(!center.composing && center.messages.isEmpty && center.latestDraft == nil, "saving clears only the draft conversation")

        for mode in ["INVALID", "ERROR", "NONZERO"] {
            center.startNew()
            center.intent = "TEST:\(mode)"
            center.send()
            try await waitForIdle(center)
            check(center.messages.last!.failed && center.latestDraft == nil, "Codex \(mode) cannot become a saved draft")
            if mode == "ERROR" {
                check(center.messages.last!.text == "Test authentication failure", "structured CLI errors replace warning noise")
            }
        }

        for provider in AutomationCenter.Generator.allCases {
            center.selectGenerator(provider)
            center.startNew()
            center.intent = "TEST:LATE"
            center.send()
            try await Task.sleep(nanoseconds: 150_000_000)
            center.startNew()
            center.intent = "TEST:SLOW"
            center.send()
            try await Task.sleep(nanoseconds: 450_000_000)
            check(center.phase == .generating && center.latestDraft == nil && !center.messages.last!.text.contains("LATE"), "\(provider.title) cancelled output cannot overwrite a new turn")
            try await waitForIdle(center)
            check(center.latestDraft?.name == "SLOW", "\(provider.title) new generation completes after cancellation")
        }

        center.selectGenerator(.claude)
        center.startNew()
        center.intent = "TEST:NO_NEWLINE"
        center.send()
        try await waitForIdle(center)
        check(center.latestDraft?.name == "NO_NEWLINE", "Claude final event without newline is parsed")
        center.clearAfterSave()
        check(!GenScratch.deletedSessions.isEmpty, "Claude generation transcript cleanup is retained")
        center.startNew()
        center.intent = "TEST:ERROR"
        center.send()
        try await waitForIdle(center)
        check(center.messages.last!.failed && center.latestDraft == nil, "Claude is_error cannot become a draft")

        ClaudeCLI.path = nil
        CodexCLI.path = nil
        let missing = AutomationCenter(defaults: defaults)
        missing.intent = "do not run"
        missing.send()
        check(!missing.hasAvailableGenerator && missing.phase == .idle && missing.messages.last!.failed, "missing CLIs fail without starting a process")
        CodexCLI.path = "/nonexistent/notchpilot-test-cli"
        let broken = AutomationCenter(defaults: defaults)
        broken.intent = "do not run"
        broken.send()
        check(broken.phase == .idle && broken.messages.last!.failed, "launch failure returns to idle")

        check(NotchAutomation.isDangerous("sudo rm -rf /tmp/example"), "danger scan still rejects destructive scripts")
        check(!NotchAutomation.isDangerous(button.script), "harmless generated script passes existing scan")
        print("All automation regression checks passed.")
    }

    static func check(_ condition: Bool, _ name: String) {
        guard condition else {
            FileHandle.standardError.write(Data("FAIL: \(name)\n".utf8))
            exit(1)
        }
        print("PASS: \(name)")
    }

    @MainActor
    static func waitForIdle(_ center: AutomationCenter) async throws {
        let deadline = Date().addingTimeInterval(6)
        while center.phase == .generating && Date() < deadline {
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        check(center.phase == .idle, "generation finishes within test deadline")
    }

    static func readRequest() throws -> [String: Any] {
        let data = try Data(contentsOf: GenScratch.dir.appendingPathComponent("last-request.json"))
        return try JSONSerialization.jsonObject(with: data) as! [String: Any]
    }
}
