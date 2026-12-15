import SwiftUI
import Foundation

/// The video shapes the app can make (issue #20 adds 4:5 and 16:9).
enum ClipFormat: String, CaseIterable, Identifiable, Sendable, Codable {
    /// 1080 × 1920, for Reels, Shorts, TikTok and Stories.
    case vertical = "9:16"
    /// 1080 × 1350, for the Instagram and Facebook feeds.
    case portrait = "4:5"
    /// 1080 × 1080, for feeds.
    case square = "1:1"
    /// 1920 × 1080, for X, YouTube and desktop screens.
    case landscape = "16:9"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .vertical: "Vertical 9:16"
        case .portrait: "Portrait 4:5"
        case .square: "Square 1:1"
        case .landscape: "Wide 16:9"
        }
    }

    /// Where the format works best.
    var hint: String {
        switch self {
        case .vertical: "Reels, TikTok, Shorts, Stories"
        case .portrait: "Instagram and Facebook feed"
        case .square: "Square, works everywhere"
        case .landscape: "X, YouTube, desktop"
        }
    }

    var size: (width: Int, height: Int) {
        switch self {
        case .vertical: (1080, 1920)
        case .portrait: (1080, 1350)
        case .square: (1080, 1080)
        case .landscape: (1920, 1080)
        }
    }

    /// Width divided by height.
    var aspectRatio: CGFloat { CGFloat(size.width) / CGFloat(size.height) }
}

/// The files of a new clip.
struct MakeClipResult: Sendable, Equatable {
    /// Absolute path of the MP4. The render writes this file after `ClipFileMaker`.
    var output: String
    /// Absolute path of the AAC audio clip. The app deletes it after the render.
    var audio: String?
    /// Absolute path of the cover JPEG.
    var cover: String?
    /// The links post text, when the links lookup worked.
    var shareText: String?
    /// Length of the finished video.
    var seconds: Double?
    /// Where the artwork came from, for example "iTunes (In Rainbows)".
    var artwork: String?
    /// Every streaming link the app found, when the links lookup worked.
    var links: EngineLinks?
}

/// Everything the app needs to make one clip.
struct MakeClipRequest: Sendable {
    var song: Song
    var source: Source
    var startSeconds: Double
    var lengthSeconds: Double
    var fadeIn: Double
    var fadeOut: Double
    var style: ClipStyle
    /// The lyric lines of the clip, with times from the start of the clip (issue #26).
    var lyrics: [TimedLyric] = []
    /// The cached song audio. Without it the app downloads the part of the clip again.
    var audioFile: URL?
    /// The clip folder in the library (clips/<uuid>/).
    var outputFolder: URL
}

/// The named steps of the make step, for the progress of a clip.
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
    static func makeClip(_ request: MakeClipRequest, files: ClipFileMaker = .app(), links: SongLinkFinder? = nil,
                         onStep: @escaping @Sendable (MakeStep?, String) -> Void) async throws -> MakeClipResult {
        var result = try await files.make(request, onStep: onStep)
        result.seconds = try await renderVideo(request, result: result) { onStep(.render, $0) }
        useOwnCover(request.style, result: &result)
        onStep(.links, "Finding streaming links…")
        var finder = links ?? SongLinkFinder.app()
        finder.log = { onStep(nil, $0) }
        let query = SongLinkQuery(song: request.song, source: request.source)
        result.links = try await finder.find(query).engineLinks
        return result
    }

    /// Draws the frame from the cover, then writes the MP4 with the audio clip.
    /// The audio file is deleted after. Returns the length of the video.
    static func renderVideo(_ request: MakeClipRequest, result: MakeClipResult,
                            onMessage: @escaping @Sendable (String) -> Void) async throws -> Double {
        guard let audioPath = result.audio else {
            throw EngineError(message: "The audio of the clip is missing.")
        }
        let audio = URL(filePath: audioPath)
        defer { try? FileManager.default.removeItem(at: audio) }
        onMessage("Rendering the video…")
        let scene = try await scene(cover: result.cover.map { URL(filePath: $0) }, request: request)
        let seconds = try await ClipRenderer.render(scene, audio: audio, to: URL(filePath: result.output)) { part in
            onMessage("Rendering the video… \(Int((part * 100).rounded())) %")
        }
        guard FileManager.default.fileExists(atPath: result.output) else {
            throw EngineError(message: "The video file is missing after the render.")
        }
        return (seconds * 100).rounded() / 100
    }

    @MainActor private static func scene(cover: URL?, request: MakeClipRequest) throws -> ClipRenderer.Scene {
        let art = cover.flatMap { PlatformImage(contentsOf: $0) }
        // A missing image file of the user gives the album art and the blurred background.
        let content = ClipContent(art: art, artist: request.song.artist, title: request.song.title,
                                  ownImage: request.style.ownImage?.load(), lyrics: request.lyrics)
        guard let scene = ClipFrame.scene(content, style: request.style) else {
            throw EngineError(message: "The frame of the video could not be drawn.")
        }
        return scene
    }

    /// With an image of the user in the style, the cover file of the clip (the image of the
    /// posts and of the Library) is that image, in place of the album art. The frame is drawn
    /// before this, because it needs the album art. A missing image file keeps the album art.
    static func useOwnCover(_ style: ClipStyle, result: inout MakeClipResult, supportFolder: URL = AppInfo.supportFolder) {
        guard let own = style.ownImage else { return }
        let image = supportFolder.appending(path: own.path)
        guard FileManager.default.fileExists(atPath: image.path) else { return }
        let cover = result.cover.map { URL(filePath: $0) }
            ?? URL(filePath: result.output).deletingPathExtension().appendingPathExtension("jpg")
        try? FileManager.default.removeItem(at: cover)
        guard (try? FileManager.default.copyItem(at: image, to: cover)) != nil else { return }
        result.cover = cover.path
    }
}

/// Turns the files of a new clip into library records.
enum MadeClip {
    /// The clip and its render records. Paths become relative to `supportFolder`.
    /// Files outside the clip folder are ignored.
    /// The links post uses the services in `selection` (the ones checked last), and the links
    /// text file gets the same text.
    static func records(for request: MakeClipRequest, clipUUID: String, result: MakeClipResult,
                        selection: Set<LinkService> = LinksPostDefaults.selection(),
                        supportFolder: URL = AppInfo.supportFolder,
                        fileSize: (URL) -> Int64? = Self.fileSize) -> (clip: Clip, renders: [Render]) {
        let look = request.style.json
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
            let format = request.style.format
            let size = kind == .video ? format.size : nil
            return Render(clipId: 0, kind: kind, format: kind == .video ? format.rawValue : nil,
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
