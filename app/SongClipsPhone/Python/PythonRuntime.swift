import Foundation
import JavaScriptCore
import os

/// The embedded Python of the iPhone app (#203). It starts once, on first use, and runs the
/// functions in `songclips_phone.py`. The build phase "Install Python" puts Python into the app.
final class PythonRuntime: @unchecked Sendable {
    static let shared = PythonRuntime()

    struct Versions: Decodable, Sendable {
        var python: String
        var ytDLP: String
        /// True when yt-dlp comes from the update in Settings, not from the app.
        var updated: Bool?
        /// Why the update did not load. The app then uses its own yt-dlp.
        var updateError: String?
        enum CodingKeys: String, CodingKey {
            case python, updated
            case ytDLP = "yt_dlp"
            case updateError = "update_error"
        }
    }

    struct PythonError: LocalizedError {
        var message: String
        var errorDescription: String? { message }
    }

    private let lock = NSLock()
    private var versions: Versions?
    private var progressHandlers: [Int64: @Sendable (Double) -> Void] = [:]
    private var cancelledJobs: Set<Int64> = []
    private var lastJob: Int64 = 0

    private init() {}

    /// Starts Python, if it is not started. Returns the versions of Python and yt-dlp.
    @discardableResult
    func start() throws -> Versions {
        lock.lock()
        defer { lock.unlock() }
        if let versions { return versions }
        guard let resources = Bundle.main.resourceURL else { throw PythonError(message: "No app resources") }
        sc_python_set_callbacks(hostEvalJavaScript, hostProgress, hostCancelled)
        // songclips_phone.py loads a yt-dlp update from this folder, when there is one.
        setenv("SONGCLIPS_YTDLP_UPDATE", PhoneYTDLP.updateFolder.path, 1)
        var error: UnsafeMutablePointer<CChar>?
        let home = resources.appending(path: "python").path
        let app = resources.appending(path: "app").path
        if sc_python_start(home, app, &error) != 0 {
            throw PythonError(message: Self.take(error) ?? "Python cannot start")
        }
        let caches = URL.cachesDirectory.appending(path: "yt-dlp")
        let text = try callLocked("configure", Self.json(["cache": caches.path]))
        let found = try JSONDecoder().decode(Versions.self, from: Data(text.utf8))
        versions = found
        return found
    }

    /// Calls a function of songclips_phone.py on this thread. Call it from a background thread.
    func call(_ function: String, _ argument: String) throws -> String {
        try start()
        return try callLocked(function, argument)
    }

    private func callLocked(_ function: String, _ argument: String) throws -> String {
        var error: UnsafeMutablePointer<CChar>?
        guard let result = sc_python_call(function, argument, &error) else {
            throw PythonError(message: Self.take(error) ?? "\(function) failed")
        }
        return Self.take(result) ?? ""
    }

    // MARK: Jobs

    func newJob(progress: (@Sendable (Double) -> Void)?) -> Int64 {
        lock.lock()
        defer { lock.unlock() }
        lastJob += 1
        if let progress { progressHandlers[lastJob] = progress }
        return lastJob
    }

    func cancel(_ job: Int64) {
        lock.lock()
        cancelledJobs.insert(job)
        lock.unlock()
    }

    func finish(_ job: Int64) {
        lock.lock()
        progressHandlers[job] = nil
        cancelledJobs.remove(job)
        lock.unlock()
    }

    fileprivate func progress(_ job: Int64, _ json: String) {
        lock.lock()
        let handler = progressHandlers[job]
        lock.unlock()
        guard let handler,
              let object = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any],
              let done = (object["done"] as? NSNumber)?.doubleValue,
              let total = (object["total"] as? NSNumber)?.doubleValue, total > 0
        else { return }
        handler(min(1, done / total))
    }

    fileprivate func isCancelled(_ job: Int64) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelledJobs.contains(job)
    }

    // MARK: Helpers

    static func json(_ object: Any) -> String {
        let data = (try? JSONSerialization.data(withJSONObject: object)) ?? Data("{}".utf8)
        return String(decoding: data, as: UTF8.self)
    }

    /// Copies a string from the bridge, then frees it.
    private static func take(_ text: UnsafeMutablePointer<CChar>?) -> String? {
        guard let text else { return nil }
        defer { sc_free(text) }
        return String(cString: text)
    }

    static let log = Logger(subsystem: "io.github.mintshows.SongClipsPhone", category: "python")
}

// MARK: - The callbacks from Python (C function pointers cannot capture, so they use `shared`)

/// Runs a script in a new JavaScriptCore context, and returns what it gives to console.log.
private func hostEvalJavaScript(_ script: UnsafePointer<CChar>,
                            _ error: UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>?) -> UnsafeMutablePointer<CChar>? {
    let source = String(cString: script)
    guard let context = JSContext() else {
        error?.pointee = strdup("JavaScriptCore cannot make a context")
        return nil
    }
    let output = LogLines()
    var failure: String?
    context.exceptionHandler = { _, exception in failure = exception?.toString() ?? "JavaScript error" }
    let log: @convention(block) () -> Void = {
        let words = (JSContext.currentArguments() as? [JSValue] ?? []).map { $0.toString() ?? "" }
        output.lines.append(words.joined(separator: " "))
    }
    let ignore: @convention(block) () -> Void = {}
    let console = JSValue(newObjectIn: context)
    console?.setObject(log, forKeyedSubscript: "log" as NSString)
    console?.setObject(ignore, forKeyedSubscript: "warn" as NSString)
    console?.setObject(ignore, forKeyedSubscript: "error" as NSString)
    console?.setObject(ignore, forKeyedSubscript: "debug" as NSString)
    context.setObject(console, forKeyedSubscript: "console" as NSString)
    context.evaluateScript(source)
    if let failure {
        error?.pointee = strdup(failure)
        return nil
    }
    return strdup(output.lines.joined(separator: "\n"))
}

private final class LogLines { var lines: [String] = [] }

private func hostProgress(_ job: Int64, _ json: UnsafePointer<CChar>) {
    PythonRuntime.shared.progress(job, String(cString: json))
}

private func hostCancelled(_ job: Int64) -> Int32 {
    PythonRuntime.shared.isCancelled(job) ? 1 : 0
}
