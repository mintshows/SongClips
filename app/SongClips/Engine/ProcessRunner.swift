import Foundation

/// An error with a message for the person who uses the app.
struct EngineError: LocalizedError, Sendable {
    var message: String
    var errorDescription: String? { message }
}

struct ProcessFailure: LocalizedError, Sendable {
    var status: Int32
    var lastLine: String?
    var errorDescription: String? { lastLine ?? "The tool stopped with code \(status)." }
}

/// Runs a command-line tool (yt-dlp) from an async context.
enum ProcessRunner {
    /// The macOS folders. A Release build runs its tools with only these folders in PATH, so that
    /// a program in another folder cannot take the place of a system tool (#193).
    static let systemPaths = ["/usr/bin", "/bin", "/usr/sbin", "/sbin"]

    /// A GUI app does not get the shell PATH, so a Debug build adds the Homebrew folders. A Debug
    /// build without the bundled tools uses the Homebrew tools (`HelperTools`).
    static var searchPaths: [String] {
        #if DEBUG
        // Test hook: -SCNoHomebrew YES hides the Homebrew tools, as on a Mac without Homebrew.
        if UserDefaults.standard.bool(forKey: "SCNoHomebrew") { return ["/usr/bin", "/bin"] }
        return ["/opt/homebrew/bin", "/usr/local/bin"] + systemPaths
        #else
        return systemPaths
        #endif
    }

    /// The PATH of a tool run. A Debug build adds the PATH of the app, a Release build does not.
    static func path(inherited: String?) -> String {
        #if DEBUG
        let extra = UserDefaults.standard.bool(forKey: "SCNoHomebrew") ? [] : [inherited ?? ""].filter { !$0.isEmpty }
        return (searchPaths + extra).joined(separator: ":")
        #else
        return systemPaths.joined(separator: ":")
        #endif
    }

    struct Output: Sendable {
        var stdout: Data
        /// The last non-empty line that went to `onLine`.
        var lastLine: String?
    }

    /// Runs the tool and returns its stdout.
    /// Each stderr line goes to `onLine`. With `mergeOutput`, stdout lines go there too, and `stdout` is empty.
    /// Task cancellation stops the process. A non-zero exit throws `ProcessFailure`.
    static func run(_ executable: String, _ arguments: [String],
                    environment extra: [String: String] = [:],
                    mergeOutput: Bool = false,
                    onLine: (@Sendable (String) -> Void)? = nil) async throws -> Output {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = path(inherited: env["PATH"])
        env.merge(extra) { _, new in new }
        process.environment = env
        let out = Pipe()
        let err = mergeOutput ? out : Pipe()
        process.standardOutput = out
        process.standardError = err
        process.standardInput = FileHandle.nullDevice

        let box = ProcessBox(process)
        try process.run()

        let lineHandle = err.fileHandleForReading
        let stdout: Task<Data, Never>? = mergeOutput ? nil : {
            let handle = out.fileHandleForReading
            return Task.detached { (try? handle.readToEnd()) ?? Data() }
        }()

        var lastLine: String?
        try await withTaskCancellationHandler {
            for try await line in lineHandle.bytes.lines {
                if !line.trimmingCharacters(in: .whitespaces).isEmpty { lastLine = line }
                onLine?(line)
            }
        } onCancel: {
            box.terminate()
        }
        let data = await stdout?.value ?? Data()
        await Task.detached { box.waitUntilExit() }.value
        try Task.checkCancellation()

        if box.status != 0 {
            throw ProcessFailure(status: box.status, lastLine: lastLine)
        }
        return Output(stdout: data, lastLine: lastLine)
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
