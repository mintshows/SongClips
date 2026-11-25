import Foundation

/// The video shapes the engine can make. M3 adds more through templates.
enum ClipFormat: String, CaseIterable, Identifiable, Sendable, Codable {
    /// 1080 × 1920, for Reels, Shorts, TikTok and Stories.
    case vertical = "9:16"
    /// 1080 × 1080, for feeds.
    case square = "1:1"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .vertical: "Vertical 9:16"
        case .square: "Square 1:1"
        }
    }

    var size: (width: Int, height: Int) {
        switch self {
        case .vertical: (1080, 1920)
        case .square: (1080, 1080)
        }
    }
}

/// The JSON that `songclip.py --json` prints after it makes a clip.
struct MakeClipResult: Decodable, Sendable, Equatable {
    /// Absolute path of the MP4.
    var output: String
    /// Absolute path of the cover JPEG.
    var cover: String?
    /// The links post text, when the links lookup worked.
    var shareText: String?
    /// Length of the finished video.
    var seconds: Double?
    /// Where the artwork came from, for example "iTunes (In Rainbows)".
    var artwork: String?
    /// Every streaming link the engine found, when the links lookup worked.
    var links: EngineLinks?

    enum CodingKeys: String, CodingKey {
        case output, cover, seconds, artwork, links
        case shareText = "share_text"
    }
}

/// Everything the engine needs to make one clip.
struct MakeClipRequest: Sendable {
    var song: Song
    var source: Source
    var startSeconds: Double
    var lengthSeconds: Double
    var fadeIn: Double
    var fadeOut: Double
    var format: ClipFormat
    /// The cached song audio. Without it the engine downloads the part again.
    var audioFile: URL?
    /// The clip folder in the library (clips/<uuid>/).
    var outputFolder: URL

    /// The `songclip.py` arguments. Values use the `--opt=value` form, and names follow `--`,
    /// so text that starts with "-" cannot become an option. The app finds the streaming links
    /// itself (`SongLinkFinder`), so the engine does not.
    var arguments: [String] {
        var args = [
            "--json", "--no-reveal", "--no-links",
            "--outdir=\(outputFolder.path)",
            "--url=\(source.url)",
            "--duration=\(Self.number(lengthSeconds))",
        ]
        if let audioFile { args.append("--audio-file=\(audioFile.path)") }
        if fadeIn > 0 { args.append("--fade-in=\(Self.number(fadeIn))") }
        if fadeOut > 0 { args.append("--fade-out=\(Self.number(fadeOut))") }
        if let album = song.album, !album.isEmpty { args.append("--album=\(album)") }
        if format == .square { args.append("--square") }
        args += ["--", song.artist, song.title, Self.number(startSeconds)]
        return args
    }

    /// 270 -> "270.00". The engine reads plain seconds.
    static func number(_ value: Double) -> String {
        String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), max(0, value))
    }
}

/// The named steps that `songclip.py --progress-json` reports while it makes a clip.
enum MakeStep: String, CaseIterable, Sendable {
    case lookup, download, artwork, render, links, done

    var label: String {
        switch self {
        case .lookup: "Look up the album"
        case .download: "Cut the audio"
        case .artwork: "Get the artwork"
        case .render: "Render the video"
        case .links: "Find streaming links"
        case .done: "Done"
        }
    }

    /// The SF Symbol for the step.
    var symbol: String {
        switch self {
        case .lookup: "opticaldisc"
        case .download: "scissors"
        case .artwork: "photo"
        case .render: "film"
        case .links: "link"
        case .done: "checkmark.circle"
        }
    }

    /// The share of the work that is complete when this step starts.
    var fraction: Double {
        Double(Self.allCases.firstIndex(of: self)!) / Double(Self.allCases.count - 1)
    }
}

extension EngineAPI {
    /// Makes the clip files in `request.outputFolder`, then finds the streaming links with
    /// `links`. Progress steps go to `onStep`. When no link source answers, the clip has only
    /// search links.
    static func makeClip(_ request: MakeClipRequest, links: SongLinkFinder? = nil,
                         onStep: @escaping @Sendable (MakeStep?, String) -> Void) async throws -> MakeClipResult {
        try FileManager.default.createDirectory(at: request.outputFolder, withIntermediateDirectories: true)
        let data = try await PythonEngine.run(request.arguments) { event in
            // The engine ends with "done", but the links step comes after it.
            let step = event.step.flatMap(MakeStep.init(rawValue:))
            onStep(step == .done ? nil : step, PythonEngine.plainMessage(event.message))
        }
        var result = try decodeResult(data)
        onStep(.links, "Finding streaming links…")
        var finder = links ?? SongLinkFinder.app()
        finder.log = { onStep(nil, $0) }
        let query = SongLinkQuery(song: request.song, source: request.source)
        result.links = try await finder.find(query).engineLinks
        return result
    }

    static func decodeResult(_ data: Data) throws -> MakeClipResult {
        let result: MakeClipResult
        do {
            result = try JSONDecoder().decode(MakeClipResult.self, from: data)
        } catch {
            throw EngineError(message: "The engine finished, but its result was not readable.")
        }
        guard FileManager.default.fileExists(atPath: result.output) else {
            throw EngineError(message: "The engine finished, but the video file is missing.")
        }
        return result
    }
}

/// Turns the engine result into library records.
enum MadeClip {
    /// The clip and its render records. Paths become relative to `supportFolder`.
    /// Files outside the clip folder are ignored.
    /// The links post uses the services in `selection` (the ones checked last), and the links
    /// text file gets the same text.
    static func records(for request: MakeClipRequest, clipUUID: String, result: MakeClipResult,
                        selection: Set<LinkService> = LinksPostDefaults.selection(),
                        supportFolder: URL = AppInfo.supportFolder,
                        fileSize: (URL) -> Int64? = Self.fileSize) -> (clip: Clip, renders: [Render]) {
        let look = try? String(data: JSONEncoder().encode(["format": request.format.rawValue]), encoding: .utf8)
        let clipLinks = result.links.map(ClipLinks.init(engineLinks:))
        let caption = clipLinks.map {
            LinksPost.make(artist: request.song.artist, title: request.song.title, links: $0, selected: selection)
        } ?? result.shareText
        let clip = Clip(uuid: clipUUID, songId: request.song.id!, sourceId: request.source.id,
                        startSeconds: request.startSeconds,
                        lengthSeconds: result.seconds ?? request.lengthSeconds,
                        fadeIn: request.fadeIn, fadeOut: request.fadeOut,
                        look: look, caption: caption, links: clipLinks?.json)

        let video = URL(filePath: result.output)
        var files: [(Render.Kind, URL)] = [(.video, video)]
        if let cover = result.cover { files.append((.cover, URL(filePath: cover))) }
        let links = video.deletingPathExtension().appendingPathExtension("txt")
        if let caption {
            if caption != result.shareText { try? (caption + "\n").write(to: links, atomically: true, encoding: .utf8) }
            files.append((.links, links))
        }

        let renders = files.compactMap { kind, url -> Render? in
            guard let path = libraryPath(for: url, in: supportFolder), let bytes = fileSize(url) else { return nil }
            let size = kind == .video ? request.format.size : nil
            return Render(clipId: 0, kind: kind, format: kind == .video ? request.format.rawValue : nil,
                          path: path, width: size?.width, height: size?.height, bytes: bytes)
        }
        return (clip, renders)
    }

    /// "/…/Application Support/<id>/clips/X/a.mp4" -> "clips/X/a.mp4"
    static func libraryPath(for file: URL, in supportFolder: URL) -> String? {
        let base = supportFolder.standardizedFileURL.path
        let path = file.standardizedFileURL.path
        let prefix = base.hasSuffix("/") ? base : base + "/"
        guard path.hasPrefix(prefix) else { return nil }
        return String(path.dropFirst(prefix.count))
    }

    static func fileSize(_ url: URL) -> Int64? {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path) else { return nil }
        return (attributes[.size] as? NSNumber)?.int64Value
    }
}
