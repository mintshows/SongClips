import AVFoundation
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Makes the files of a clip before the render: the audio clip (AAC) and the cover (JPEG).
/// It replaces the make step of songclip.py (`--no-video`), with the same steps and file names.
/// AVFoundation cuts the audio (`AudioClip`), so the app does not need ffmpeg.
struct ClipFileMaker: Sendable {
    var http: any HTTPClient
    var youtube: any YouTubeClient
    /// The whole song audio of a video: from the cache, or downloaded into it.
    var songAudio: @Sendable (_ videoID: String, _ url: String) async throws -> URL = { videoID, url in
        try await AudioCache.audioFile(videoID: videoID, url: url)
    }

    static func app() -> ClipFileMaker {
        ClipFileMaker(http: URLSessionHTTPClient(), youtube: YTDLPClient())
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

        let audioFile = output.deletingPathExtension().appendingPathExtension("m4a")
        let songFile: URL
        if let file = request.audioFile {
            onStep(.download, "Cutting the audio from the saved song…")
            songFile = file
        } else {
            onStep(.download, "Downloading the song…")
            songFile = try await songAudio(source.youtubeId, source.url)
            onStep(.download, "Cutting the audio…")
        }
        try AudioClip.cut(songFile, start: request.startSeconds, length: seconds,
                          fadeIn: request.fadeIn, fadeOut: request.fadeOut, to: audioFile)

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
        let made = try await Self.duration(of: audioFile)
        return MakeClipResult(output: output.path, audio: audioFile.path, cover: cover.path,
                              seconds: (made * 100).rounded() / 100, artwork: artSource)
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
