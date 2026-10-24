import Foundation
import Darwin

@main
enum FakeGenerator {
    static func main() throws {
        let args = Array(CommandLine.arguments.dropFirst())
        let prompt = String(data: FileHandle.standardInput.readDataToEndOfFile(), encoding: .utf8) ?? ""
        let mode = prompt.components(separatedBy: "TEST:").last?.split(whereSeparator: { $0.isWhitespace }).first.map(String.init) ?? "OK"
        let isCodex = args.first == "exec"
        let recordURL = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("last-request.json")
        try JSONSerialization.data(withJSONObject: ["arguments": args, "prompt": prompt]).write(to: recordURL)

        if mode == "LATE" {
            signal(SIGTERM, SIG_IGN)
            usleep(350_000)
        } else if mode == "SLOW" {
            usleep(850_000)
        }

        let draft: [String: Any] = [
            "name": mode, "icon": "bolt.fill", "runner": "zsh",
            "script": "printf '%s\\n' 'test only'", "summary": "A harmless test draft",
        ]
        let data = try JSONSerialization.data(withJSONObject: draft, options: [.sortedKeys])
        let json = String(decoding: data, as: UTF8.self)

        if isCodex {
            guard let index = args.firstIndex(of: "--output-last-message"), index + 1 < args.count else { exit(2) }
            let result = URL(fileURLWithPath: args[index + 1])
            if mode == "ERROR" {
                emit(["type": "turn.failed", "error": ["message": "Test authentication failure"]])
                FileHandle.standardError.write(Data("WARN plugin icon noise\n".utf8))
                exit(1)
            }
            if mode == "WARNING" {
                FileHandle.standardError.write(Data("WARN plugin icon noise\n".utf8))
            }
            let resultText = mode == "INVALID" ? "not JSON" : (mode == "FENCED" ? "```json\n\(json)\n```" : json)
            try resultText.write(to: result, atomically: true, encoding: .utf8)
            emit(["type": "item.completed", "item": ["type": "agent_message", "text": json]])
            if mode == "NONZERO" { exit(1) }
        } else {
            emit(["type": "stream_event", "event": ["type": "content_block_delta", "delta": ["type": "text_delta", "text": mode]]])
            let result: [String: Any] = ["type": "result", "is_error": mode == "ERROR", "result": "Test Claude failure", "structured_output": draft]
            emit(result, newline: mode != "NO_NEWLINE")
        }
    }

    private static func emit(_ object: [String: Any], newline: Bool = true) {
        let data = try! JSONSerialization.data(withJSONObject: object)
        FileHandle.standardOutput.write(data)
        if newline { FileHandle.standardOutput.write(Data([0x0A])) }
    }
}
