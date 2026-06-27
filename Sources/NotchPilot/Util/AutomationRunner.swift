import Foundation

/// Executes a saved automation's frozen script. Runs confirm-free (the user opted for one-tap), off the
/// main thread, and reports exit code + combined output back on the main actor. The script is written to
/// a temp file so multi-line zsh/AppleScript runs cleanly. First-run AppleEvents prompts (Mail/System
/// Events) are raised by macOS itself; a denied permission surfaces as a non-zero exit + stderr.
enum AutomationRunner {

    struct Result { let exitCode: Int32; let output: String }

    @MainActor
    static func run(_ button: AutomationButton, completion: @escaping (Result) -> Void) {
        let runner = button.runner
        let script = button.script
        DispatchQueue.global(qos: .userInitiated).async {
            let result = execute(runner: runner, script: script)
            DispatchQueue.main.async { completion(result) }
        }
    }

    private static func execute(runner: AutomationButton.Runner, script: String) -> Result {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("np-automation-\(UUID().uuidString)")
            .appendingPathExtension(runner == .osascript ? "applescript" : "sh")
        defer { try? FileManager.default.removeItem(at: tmp) }
        do {
            try script.write(to: tmp, atomically: true, encoding: .utf8)
        } catch {
            return Result(exitCode: -1, output: L("auto.run_write_failed", error.localizedDescription))
        }

        let p = Process()
        switch runner {
        case .osascript:
            p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            p.arguments = [tmp.path]
        case .zsh:
            p.executableURL = URL(fileURLWithPath: "/bin/zsh")
            // -f: skip ALL startup files (.zshenv/.zprofile/.zshrc/.zlogin) so the script runs with exactly
            // the PATH/env we pin below — no dotfile side effects, PATH clobbering, or output pollution.
            p.arguments = ["-f", tmp.path]
        }
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = "\(NSHomeDirectory())/.local/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        p.environment = env

        let outPipe = Pipe(), errPipe = Pipe()
        p.standardOutput = outPipe
        p.standardError = errPipe

        do {
            try p.run()
        } catch {
            return Result(exitCode: -1, output: L("auto.run_launch_failed", error.localizedDescription))
        }
        // Drain both pipes CONCURRENTLY so a script with large stdout+stderr can't deadlock on a full pipe.
        var outData = Data(), errData = Data()
        let g = DispatchGroup()
        g.enter(); DispatchQueue.global().async { outData = (try? outPipe.fileHandleForReading.readToEnd()) ?? Data(); g.leave() }
        g.enter(); DispatchQueue.global().async { errData = (try? errPipe.fileHandleForReading.readToEnd()) ?? Data(); g.leave() }
        g.wait()
        p.waitUntilExit()

        let out = String(data: outData, encoding: .utf8) ?? ""
        let err = String(data: errData, encoding: .utf8) ?? ""
        let combined = [out, err].filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            .joined(separator: "\n")
        return Result(exitCode: p.terminationStatus, output: combined)
    }
}
