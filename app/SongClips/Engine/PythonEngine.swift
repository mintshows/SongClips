import Foundation

/// A line that `songclip.py --progress-json` writes to stderr.
struct EngineEvent: Decodable, Sendable, Equatable {
    var type: String
    var step: String?
    var message: String
}

struct EngineError: LocalizedError, Sendable {
    var message: String
    var errorDescription: String? { message }
}

/// Runs the Python scripts that ship inside the app (Resources/engine/).
/// M5 replaces this with Swift code.
enum PythonEngine {
    static var scriptURL: URL? {
        Bundle.main.url(forResource: "songclip", withExtension: "py", subdirectory: "engine")
    }

    /// Runs `songclip.py` with the arguments and returns its stdout.
    /// Progress lines from stderr go to `onEvent`. Task cancellation stops the process.
    static func run(_ arguments: [String],
                    onEvent: (@Sendable (EngineEvent) -> Void)? = nil) async throws -> Data {
        guard let script = scriptURL else {
            throw EngineError(message: "The engine scripts are missing from the app.")
        }
        guard let python = ProcessRunner.findTool("python3") else {
            throw EngineError(message: "Python 3 was not found. Install it with: brew install python")
        }
        do {
            let output = try await ProcessRunner.run(
                python, ["-u", script.path, "--progress-json"] + arguments,
                environment: ["PYTHONIOENCODING": "utf-8"]
            ) { line in onEvent?(event(from: line)) }
            return output.stdout
        } catch let failure as ProcessFailure {
            let message = failure.lastLine.map { plainMessage(event(from: $0).message) }
            throw EngineError(message: message ?? "The engine stopped with code \(failure.status).")
        }
    }

    /// The engine message without its leading emoji or arrows, with a capital first letter.
    /// "🍎 looking up album …" -> "Looking up album …". The app shows SF Symbols instead.
    static func plainMessage(_ message: String) -> String {
        let text = message.drop { !($0.isLetter || $0.isNumber || $0 == "/" || $0 == "\"" || $0 == "(") }
        guard let first = text.first else { return "" }
        return first.uppercased() + text.dropFirst()
    }

    /// JSON lines become events; any other line (for example a Python traceback) becomes a log event.
    static func event(from line: String) -> EngineEvent {
        if let data = line.data(using: .utf8),
           let event = try? JSONDecoder().decode(EngineEvent.self, from: data) {
            return event
        }
        return EngineEvent(type: "log", step: nil, message: line)
    }
}
