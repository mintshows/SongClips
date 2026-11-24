import Foundation

/// Downloads the whole song audio once per YouTube video into cache/audio/.
enum AudioCache {
    /// The path stored in the library, relative to the support folder.
    static func libraryPath(forVideo id: String) -> String {
        let safe = id.replacingOccurrences(of: "[^A-Za-z0-9_-]", with: "_", options: .regularExpression)
        return "cache/audio/\(safe).m4a"
    }

    /// Returns the cached file, or downloads it with yt-dlp. `onProgress` gets 0...1 when yt-dlp reports it.
    static func audioFile(videoID: String, url: String,
                          onProgress: (@Sendable (Double) -> Void)? = nil) async throws -> URL {
        let target = AppInfo.fileURL(forLibraryPath: libraryPath(forVideo: videoID))
        if FileManager.default.fileExists(atPath: target.path) { return target }

        guard let ytdlp = ProcessRunner.findTool("yt-dlp") else {
            throw EngineError(message: "yt-dlp was not found. Install it with: brew install yt-dlp")
        }
        let folder = target.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let partial = folder.appending(path: "download-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: partial, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: partial) }

        do {
            // AAC (m4a) first, because AVFoundation reads it directly.
            _ = try await ProcessRunner.run(
                ytdlp, ["-f", "bestaudio[ext=m4a]/bestaudio", "--no-playlist", "--newline", "--no-warnings",
                        "-o", partial.appending(path: "audio.%(ext)s").path, url],
                mergeOutput: true
            ) { line in
                if let value = downloadProgress(in: line) { onProgress?(value) }
            }
        } catch let failure as ProcessFailure {
            throw EngineError(message: "The audio download failed: \(failure.localizedDescription)")
        }

        guard let downloaded = try FileManager.default.contentsOfDirectory(at: partial, includingPropertiesForKeys: nil)
            .first(where: { $0.lastPathComponent.hasPrefix("audio.") && $0.pathExtension != "part" }) else {
            throw EngineError(message: "The audio download made no file.")
        }
        if downloaded.pathExtension.lowercased() == "m4a" {
            try FileManager.default.moveItem(at: downloaded, to: target)
        } else {
            try await convertToM4A(downloaded, to: target)
        }
        return target
    }

    /// For a source with no m4a format (for example only webm/opus).
    private static func convertToM4A(_ source: URL, to target: URL) async throws {
        guard let ffmpeg = ProcessRunner.findTool("ffmpeg") else {
            throw EngineError(message: "ffmpeg was not found. Install it with: brew install ffmpeg")
        }
        do {
            _ = try await ProcessRunner.run(ffmpeg, ["-y", "-v", "error", "-i", source.path, "-vn",
                                                     "-c:a", "aac", "-b:a", "256k", target.path])
        } catch let failure as ProcessFailure {
            throw EngineError(message: "The audio conversion failed: \(failure.localizedDescription)")
        }
    }

    /// "[download]  42.3% of 5.12MiB at 1.2MiB/s ETA 00:03" -> 0.423
    static func downloadProgress(in line: String) -> Double? {
        guard line.hasPrefix("[download]"),
              let match = line.firstMatch(of: /(\d{1,3}(?:\.\d+)?)%/),
              let value = Double(match.1) else { return nil }
        return min(1, value / 100)
    }
}
