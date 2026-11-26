import AVFoundation
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Makes the files of a clip before the render: the audio clip (AAC) and the cover (JPEG).
/// It replaces the make step of songclip.py (`--no-video`), with the same steps and file names.
struct ClipFileMaker: Sendable {
    var http: any HTTPClient
    var youtube: any YouTubeClient
    var audio: any AudioTools
    /// The parent of the work folder of each clip. The work folder is deleted at the end.
    var workFolder = FileManager.default.temporaryDirectory

    static func app() -> ClipFileMaker {
        ClipFileMaker(http: URLSessionHTTPClient(), youtube: YTDLPClient(), audio: CommandLineAudioTools())
    }

    /// Makes `<name>.m4a` and `<name>.jpg` in the clip folder. `output` is the path of the
    /// video that the render writes later.
    func make(_ request: MakeClipRequest, onStep: @escaping @Sendable (MakeStep?, String) -> Void) async throws -> MakeClipResult {
        let song = request.song, source = request.source
        try FileManager.default.createDirectory(at: request.outputFolder, withIntermediateDirectories: true)

        onStep(.lookup, "Looking up the album on iTunes…")
        let finder = SongLinkFinder(http: http, spotify: nil, log: { onStep(nil, $0) })
        var track = await finder.itunesTrack(SongLinkQuery(song: song, source: source))
        // Do not put the cover of another artist on a pasted video.
        if let found = track, (song.album ?? "").isEmpty, !Self.sameArtist(found.artistName, song.artist) {
            track = nil
        }

        var video: VideoEntry?
        var length = source.durationSeconds ?? 0
        if length <= 0 {
            video = try await youtube.video(source.url)
            length = video?.duration ?? 0
        }
        if length > 0 && request.startSeconds >= length {
            throw EngineError(message: "The start \(Self.timestamp(request.startSeconds)) is after the end of the video (\(Self.timestamp(length))).")
        }
        let seconds = length > 0 ? min(request.lengthSeconds, length - request.startSeconds) : request.lengthSeconds
        let name = Self.fileName(artist: song.artist, title: song.title, start: request.startSeconds,
                                 length: seconds, live: SourceRanking.isLive(source.title))
        let output = request.outputFolder.appending(path: name + ".mp4")

        let work = workFolder.appending(path: "songclip-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: work) }

        let clip = work.appending(path: "clip.m4a")
        if let file = request.audioFile {
            onStep(.download, "Cutting the audio from the saved song…")
            try await audio.cut(file, start: request.startSeconds, length: seconds,
                                fadeIn: request.fadeIn, fadeOut: request.fadeOut, to: clip)
        } else {
            try await download(source.url, start: request.startSeconds, length: seconds,
                               request: request, into: work, clip: clip, onStep: onStep)
        }

        onStep(.artwork, "Getting the artwork…")
        var art: Data?, artSource = ""
        if let url = track?.artworkUrl100.flatMap({ URL(string: $0.replacingOccurrences(of: "100x100bb", with: "1400x1400bb")) }),
           let data = await download(url) {
            art = data
            artSource = "iTunes (\(track?.collectionName ?? ""))"
        }
        if art == nil {
            if video?.thumbnails == nil { video = try? await youtube.video(source.url) }
            if let data = await thumbnail(of: video) {
                art = data
                artSource = "YouTube thumbnail"
            }
        }
        guard let art else { throw EngineError(message: "No artwork was found for the clip.") }
        onStep(nil, "Using the artwork from \(artSource)")

        let cover = output.deletingPathExtension().appendingPathExtension("jpg")
        try Self.saveCover(art, to: cover)
        let audioFile = output.deletingPathExtension().appendingPathExtension("m4a")
        try? FileManager.default.removeItem(at: audioFile)
        try FileManager.default.moveItem(at: clip, to: audioFile)
        let made = try await Self.duration(of: audioFile)
        return MakeClipResult(output: output.path, audio: audioFile.path, cover: cover.path,
                              seconds: (made * 100).rounded() / 100, artwork: artSource)
    }

    /// Downloads only the part of the clip. When that fails or gives too little audio, it
    /// downloads the whole song and cuts the clip from it.
    private func download(_ url: String, start: Double, length: Double, request: MakeClipRequest,
                          into work: URL, clip: URL, onStep: @escaping @Sendable (MakeStep?, String) -> Void) async throws {
        onStep(.download, "Downloading \(Self.timestamp(start))–\(Self.timestamp(start + length))…")
        do {
            let part = try await audio.download(url, section: start...(start + length), into: work, name: "section")
            try await audio.cut(part, start: 0, length: length, fadeIn: request.fadeIn, fadeOut: request.fadeOut, to: clip)
            if try await Self.duration(of: clip) >= length - 1.5 { return }
            onStep(nil, "The part was too short. Downloading the whole song…")
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            onStep(nil, "The part download failed (\(error.localizedDescription)). Downloading the whole song…")
        }
        try? FileManager.default.removeItem(at: clip)
        let full = try await audio.download(url, section: nil, into: work, name: "full")
        try await audio.cut(full, start: start, length: length, fadeIn: request.fadeIn, fadeOut: request.fadeOut, to: clip)
    }

    private func download(_ url: URL) async -> Data? {
        guard let (data, _) = try? await http.checked(URLRequest("GET", url)), !data.isEmpty else { return nil }
        return data
    }

    /// The largest thumbnail of the video that downloads.
    private func thumbnail(of video: VideoEntry?) async -> Data? {
        let thumbnails = (video?.thumbnails ?? []).sorted { ($0.width ?? 0) * ($0.height ?? 0) > ($1.width ?? 0) * ($1.height ?? 0) }
        for thumbnail in thumbnails {
            if let url = URL(string: thumbnail.url), let data = await download(url) { return data }
        }
        return nil
    }

    // MARK: Helpers

    /// Python's `names_match`: one artist name has the other in it.
    static func sameArtist(_ found: String?, _ wanted: String) -> Bool {
        let a = SourceRanking.norm(wanted), m = SourceRanking.norm(found ?? "")
        return !a.isEmpty && (m.contains(a) || a.contains(m))
    }

    /// 102.4 -> "1:42". A half second rounds to the even number, as in Python.
    static func timestamp(_ seconds: Double) -> String {
        let s = Int(seconds.rounded(.toNearestOrEven))
        return "\(s / 60):" + String(format: "%02d", s % 60)
    }

    /// "Artist - Song (1m42s, 45s, live)". The length shows when it is not 30 s.
    static func fileName(artist: String, title: String, start: Double, length: Double, live: Bool) -> String {
        let stamp = timestamp(start).replacingOccurrences(of: ":", with: "m") + "s"
        let rounded = Int(length.rounded(.toNearestOrEven))
        let lengthTag = (rounded == 30 ? "" : ", \(rounded)s") + (live ? ", live" : "")
        return "\(safeName(artist)) - \(safeName(title)) (\(stamp)\(lengthTag))"
    }

    /// The name without the characters that a file name cannot have.
    static func safeName(_ text: String) -> String {
        text.replacing(/[\\\/:*?"<>|]+/, with: " ").replacing(/\s+/, with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The artwork as a square JPEG, cut from the center, at most 1400 × 1400.
    static func saveCover(_ data: Data, to url: URL, maxSize: Int = 1400) throws {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            throw EngineError(message: "The artwork is not an image.")
        }
        let side = min(image.width, image.height)
        let square = CGRect(x: (image.width - side) / 2, y: (image.height - side) / 2, width: side, height: side)
        guard var cover = image.cropping(to: square) else { throw EngineError(message: "The artwork could not be cut.") }
        if side > maxSize {
            let space = CGColorSpace(name: CGColorSpace.sRGB)!
            guard let context = CGContext(data: nil, width: maxSize, height: maxSize, bitsPerComponent: 8, bytesPerRow: 0,
                                          space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else {
                throw EngineError(message: "The artwork could not be resized.")
            }
            context.interpolationQuality = .high
            context.draw(cover, in: CGRect(x: 0, y: 0, width: maxSize, height: maxSize))
            guard let resized = context.makeImage() else { throw EngineError(message: "The artwork could not be resized.") }
            cover = resized
        }
        guard let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else {
            throw EngineError(message: "The cover file could not be written.")
        }
        CGImageDestinationAddImage(destination, cover, [kCGImageDestinationLossyCompressionQuality: 0.92] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw EngineError(message: "The cover file could not be written.") }
    }

    /// The length of an audio file, in seconds.
    static func duration(of url: URL) async throws -> Double {
        try await AVURLAsset(url: url).load(.duration).seconds
    }
}

// MARK: - Audio tools

/// Downloads and cuts audio. The app uses yt-dlp and ffmpeg. The tests use a fake.
protocol AudioTools: Sendable {
    /// Cuts `length` seconds from `start` into an AAC file, with the fades.
    func cut(_ file: URL, start: Double, length: Double, fadeIn: Double, fadeOut: Double, to output: URL) async throws
    /// Downloads the audio of the video into `folder` as `<name>.<ext>`: only the section, or
    /// the whole song when `section` is nil. Returns the file.
    func download(_ url: String, section: ClosedRange<Double>?, into folder: URL, name: String) async throws -> URL
}

struct CommandLineAudioTools: AudioTools {
    static func cutArguments(_ file: URL, start: Double, length: Double, fadeIn: Double, fadeOut: Double, to output: URL) -> [String] {
        var fades: [String] = []
        if fadeIn > 0 { fades.append("afade=t=in:st=0:d=\(number(fadeIn))") }
        if fadeOut > 0 { fades.append("afade=t=out:st=\(number(max(0, length - fadeOut))):d=\(number(fadeOut))") }
        return ["-y", "-v", "error", "-ss", number(start), "-i", file.path, "-t", number(length), "-vn"]
            + (fades.isEmpty ? [] : ["-af", fades.joined(separator: ",")])
            + ["-c:a", "aac", "-b:a", "256k", "-ar", "44100", output.path]
    }

    static func downloadArguments(_ url: String, section: ClosedRange<Double>?, into folder: URL, name: String) -> [String] {
        ["-f", "bestaudio/best", "--no-playlist", "--no-warnings"]
            + (section.map { ["--download-sections", "*\(number($0.lowerBound))-\(number($0.upperBound))"] } ?? [])
            + ["-o", folder.appending(path: "\(name).%(ext)s").path, "--", url]
    }

    /// 270 -> "270.000", in the format that ffmpeg and yt-dlp read in each locale.
    static func number(_ value: Double) -> String {
        String(format: "%.3f", locale: Locale(identifier: "en_US_POSIX"), value)
    }

    func cut(_ file: URL, start: Double, length: Double, fadeIn: Double, fadeOut: Double, to output: URL) async throws {
        let ffmpeg = try Self.tool("ffmpeg")
        do {
            _ = try await ProcessRunner.run(ffmpeg, Self.cutArguments(file, start: start, length: length,
                                                                      fadeIn: fadeIn, fadeOut: fadeOut, to: output))
        } catch let failure as ProcessFailure {
            throw EngineError(message: "The audio cut failed: \(failure.localizedDescription)")
        }
    }

    func download(_ url: String, section: ClosedRange<Double>?, into folder: URL, name: String) async throws -> URL {
        let ytdlp = try Self.tool("yt-dlp")
        do {
            _ = try await ProcessRunner.run(ytdlp, Self.downloadArguments(url, section: section, into: folder, name: name))
        } catch let failure as ProcessFailure {
            throw EngineError(message: "The audio download failed: \(YTDLPClient.plainError(failure.localizedDescription))")
        }
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        guard let file = files.first(where: { $0.lastPathComponent.hasPrefix("\(name).") && $0.pathExtension != "part" }) else {
            throw EngineError(message: "The audio download made no file.")
        }
        return file
    }

    private static func tool(_ name: String) throws -> String {
        guard let path = ProcessRunner.findTool(name) else {
            throw EngineError(message: "\(name) was not found. Install it with: brew install \(name)")
        }
        return path
    }
}
