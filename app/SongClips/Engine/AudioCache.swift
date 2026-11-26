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

        let command = try HelperTools.app.ytDLPCommand()
        let folder = target.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let partial = folder.appending(path: "download-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: partial, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: partial) }

        do {
            // Only AAC (m4a), because AVFoundation reads it and the app has no ffmpeg.
            _ = try await ProcessRunner.run(
                command.tool, command.arguments + downloadArguments(url: url, into: partial),
                mergeOutput: true
            ) { line in
                if let value = downloadProgress(in: line) { onProgress?(value) }
            }
        } catch let failure as ProcessFailure {
            throw EngineError(message: downloadError(failure.localizedDescription))
        }

        guard let downloaded = try FileManager.default.contentsOfDirectory(at: partial, includingPropertiesForKeys: nil)
            .first(where: { $0.lastPathComponent.hasPrefix("audio.") && $0.pathExtension.lowercased() == "m4a" }) else {
            throw EngineError(message: "The audio download made no file.")
        }
        try FileManager.default.moveItem(at: downloaded, to: target)
        return target
    }

    static func downloadArguments(url: String, into folder: URL) -> [String] {
        ["-f", "bestaudio[ext=m4a]", "--no-playlist", "--newline", "--no-warnings",
         "-o", folder.appending(path: "audio.%(ext)s").path, "--", url]
    }

    /// The message for a failed download. A video with no AAC audio gets a clear message.
    static func downloadError(_ line: String) -> String {
        if line.contains("Requested format is not available") {
            return "This video has no AAC audio, so the app cannot use it. Choose another audio source."
        }
        return "The audio download failed: \(YTDLPClient.plainError(line))"
    }

    /// "[download]  42.3% of 5.12MiB at 1.2MiB/s ETA 00:03" -> 0.423
    static func downloadProgress(in line: String) -> Double? {
        guard line.hasPrefix("[download]"),
              let match = line.firstMatch(of: /(\d{1,3}(?:\.\d+)?)%/),
              let value = Double(match.1) else { return nil }
        return min(1, value / 100)
    }
}
