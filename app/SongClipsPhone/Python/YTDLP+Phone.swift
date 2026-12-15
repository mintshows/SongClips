import Foundation

/// yt-dlp on the iPhone: yt-dlp in the embedded Python (`PhoneYTDLP`). See `YTDLP`.
extension YTDLP {
    static func output(_ arguments: [String]) async throws -> Data {
        do {
            return try await PhoneYTDLP.json(arguments).json
        } catch let error as PythonRuntime.PythonError {
            if Task.isCancelled { throw CancellationError() }
            throw EngineError(message: YTDLPClient.plainError(error.ytDLPText))
        }
    }

    static func download(_ arguments: [String], progress: (@Sendable (Double) -> Void)?) async throws {
        do {
            _ = try await PhoneYTDLP.download(arguments, progress: progress ?? { _ in })
        } catch let error as PythonRuntime.PythonError {
            if Task.isCancelled { throw CancellationError() }
            throw EngineError(message: error.ytDLPText)
        }
    }
}

private extension PythonRuntime.PythonError {
    /// The message without the name of the Python error type that PythonHost.c puts first.
    var ytDLPText: String {
        for prefix in ["RuntimeError: ", "ValueError: "] where message.hasPrefix(prefix) {
            return String(message.dropFirst(prefix.count))
        }
        return message
    }
}
