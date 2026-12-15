import Foundation

/// An error with a message for the person who uses the app.
struct EngineError: LocalizedError, Sendable {
    var message: String
    var errorDescription: String? { message }
}

/// The 2 yt-dlp jobs of the app: read the JSON of a search or a video, and download the audio (#205).
///
/// Each platform has its own file with the two functions, with the same arguments:
/// - Mac (`YTDLP+Mac.swift`): runs the bundled yt-dlp program.
/// - iPhone (`SongClipsPhone/Python/YTDLP+Phone.swift`): runs yt-dlp in the embedded Python.
///
/// ```
/// static func output(_ arguments: [String]) async throws -> Data
/// static func download(_ arguments: [String], progress: (@Sendable (Double) -> Void)?) async throws
/// ```
///
/// `output` returns what `yt-dlp <arguments>` prints. Use it with -J. A failure throws an
/// `EngineError` with the yt-dlp error, without "ERROR: ". `download` gives the progress from 0 to 1.
/// A failure throws an `EngineError` with the yt-dlp error text.
enum YTDLP {}
