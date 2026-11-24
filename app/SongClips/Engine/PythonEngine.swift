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
    /// A GUI app does not get the shell PATH, so Homebrew folders are added here.
    static let searchPaths = ["/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin"]

    static var scriptURL: URL? {
        Bundle.main.url(forResource: "songclip", withExtension: "py", subdirectory: "engine")
    }

    static func findTool(_ name: String) -> String? {
        searchPaths.map { "\($0)/\(name)" }.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    /// Runs `songclip.py` with the arguments and returns its stdout.
    /// Progress lines from stderr go to `onEvent`. Task cancellation stops the process.
    static func run(_ arguments: [String],
                    onEvent: (@Sendable (EngineEvent) -> Void)? = nil) async throws -> Data {
        guard let script = scriptURL else {
            throw EngineError(message: "The engine scripts are missing from the app.")
        }
        guard let python = findTool("python3") else {
            throw EngineError(message: "Python 3 was not found. Install it with: brew install python")
        }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: python)
        process.arguments = ["-u", script.path, "--progress-json"] + arguments
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = (searchPaths + [env["PATH"] ?? ""]).joined(separator: ":")
        env["PYTHONIOENCODING"] = "utf-8"
        process.environment = env
        let out = Pipe(), err = Pipe()
        process.standardOutput = out
        process.standardError = err
        process.standardInput = FileHandle.nullDevice

        let box = ProcessBox(process)
        try process.run()

        let outHandle = out.fileHandleForReading
        let errHandle = err.fileHandleForReading
        let stdout = Task.detached { (try? outHandle.readToEnd()) ?? Data() }

        var lastMessage: String?
        try await withTaskCancellationHandler {
            for try await line in errHandle.bytes.lines {
                let event = Self.event(from: line)
                lastMessage = event.message
                onEvent?(event)
            }
        } onCancel: {
            box.terminate()
        }
        let data = await stdout.value
        await Task.detached { box.waitUntilExit() }.value
        try Task.checkCancellation()

        if box.status != 0 {
            throw EngineError(message: lastMessage ?? "The engine stopped with code \(box.status).")
        }
        return data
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

/// Process is not Sendable. This box is the only place that touches it after launch.
private final class ProcessBox: @unchecked Sendable {
    private let process: Process
    init(_ process: Process) { self.process = process }

    func terminate() { if process.isRunning { process.terminate() } }
    func waitUntilExit() { process.waitUntilExit() }
    var status: Int32 { process.terminationStatus }
}
