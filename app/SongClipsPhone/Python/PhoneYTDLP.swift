import Foundation

/// yt-dlp on the iPhone (#203). It takes the same arguments as the yt-dlp program on the Mac,
/// but it runs inside the app, in the embedded Python.
enum PhoneYTDLP {
    private struct DownloadResult: Decodable {
        var log: [String]
    }

    /// Starts Python and yt-dlp. Returns "Python 3.15.3, yt-dlp 2026.12.12".
    static func versions() async throws -> String {
        try await background {
            let versions = try PythonRuntime.shared.start()
            return "Python \(versions.python), yt-dlp \(versions.ytDLP)"
        }
    }

    /// The folder of the yt-dlp update from Settings (#213). The app bundle cannot change, so
    /// the update goes here. Python loads it first at the next start of the app.
    static var updateFolder: URL { URL.applicationSupportDirectory.appending(path: "yt-dlp-update", directoryHint: .isDirectory) }

    /// The result of an update check.
    struct UpdateResult: Decodable, Sendable {
        /// "current" or "updated".
        var status: String
        var version: String
        var isUpdated: Bool { status == "updated" }
    }

    /// Gets the newest yt-dlp from PyPI into `updateFolder`. It is used after the next start.
    static func update(force: Bool = false) async throws -> UpdateResult {
        let folder = updateFolder
        try FileManager.default.createDirectory(at: folder.deletingLastPathComponent(), withIntermediateDirectories: true)
        let text = try await background {
            try PythonRuntime.shared.call("update_ytdlp", PythonRuntime.json(["folder": folder.path, "force": force]))
        }
        return try JSONDecoder().decode(UpdateResult.self, from: Data(text.utf8))
    }

    /// Removes the update. The app uses its own yt-dlp after the next start.
    static func removeUpdate() throws {
        if FileManager.default.fileExists(atPath: updateFolder.path) {
            try FileManager.default.removeItem(at: updateFolder)
        }
    }

    static var hasUpdate: Bool { FileManager.default.fileExists(atPath: updateFolder.path) }

    /// The versions of Python and yt-dlp, and where yt-dlp comes from.
    static func runtimeVersions() async throws -> PythonRuntime.Versions {
        try await background { try PythonRuntime.shared.start() }
    }

    /// Like `yt-dlp <arguments>` with -J in the arguments: the info JSON of the first link, and the log.
    static func json(_ arguments: [String]) async throws -> (json: Data, log: [String]) {
        let text = try await run(arguments, progress: nil)
        let object = try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any] ?? [:]
        let info = try JSONSerialization.data(withJSONObject: object["json"] ?? [String: Any]())
        return (info, object["log"] as? [String] ?? [])
    }

    /// Like `yt-dlp <arguments>`: downloads. Returns the log.
    static func download(_ arguments: [String], progress: @escaping @Sendable (Double) -> Void) async throws -> [String] {
        let text = try await run(arguments, progress: progress)
        return try JSONDecoder().decode(DownloadResult.self, from: Data(text.utf8)).log
    }

    private static func run(_ arguments: [String], progress: (@Sendable (Double) -> Void)?) async throws -> String {
        let runtime = PythonRuntime.shared
        let job = runtime.newJob(progress: progress)
        defer { runtime.finish(job) }
        let argument = PythonRuntime.json(["arguments": arguments, "job": job])
        return try await withTaskCancellationHandler {
            try await background { try runtime.call("run", argument) }
        } onCancel: {
            runtime.cancel(job)
        }
    }

    /// Runs blocking work on a background thread.
    private static func background<T: Sendable>(_ work: @escaping @Sendable () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(with: Result { try work() })
            }
        }
    }
}
