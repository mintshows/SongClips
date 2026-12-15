import Foundation

/// yt-dlp on the Mac: the bundled yt-dlp program (`HelperTools`, `ProcessRunner`). See `YTDLP`.
extension YTDLP {
    static func output(_ arguments: [String]) async throws -> Data {
        let command = try HelperTools.app.ytDLPCommand()
        do {
            return try await ProcessRunner.run(command.tool, command.arguments + arguments).stdout
        } catch let failure as ProcessFailure {
            throw EngineError(message: failure.lastLine.map(YTDLPClient.plainError) ?? "yt-dlp stopped with code \(failure.status).")
        }
    }

    static func download(_ arguments: [String], progress: (@Sendable (Double) -> Void)?) async throws {
        let command = try HelperTools.app.ytDLPCommand()
        do {
            _ = try await ProcessRunner.run(command.tool, command.arguments + arguments, mergeOutput: true) { line in
                if let value = AudioCache.downloadProgress(in: line) { progress?(value) }
            }
        } catch let failure as ProcessFailure {
            throw EngineError(message: failure.localizedDescription)
        }
    }
}
