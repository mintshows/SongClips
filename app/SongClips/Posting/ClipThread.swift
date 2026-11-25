import AVFoundation
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// What direct posting sends to a site: a thread of two posts.
/// - Post 1: the caption with the clip video.
/// - Post 2: a reply with the links post (the streaming links) and the cover image.
struct ClipThread: Equatable, Sendable {
    var caption: String
    var video: URL
    /// Width and height of the video, when the library knows them.
    var videoSize: PixelSize?
    /// The links post. Nil when there is no reply.
    var reply: String?
    var cover: URL?
    var artist: String
    var title: String
    /// The use of the image of the user in the clip style. Then the cover is that image.
    var ownImage: OwnImage.Use? = nil

    var videoAlt: String {
        ownImage == .cover ? "Audio clip of \"\(title)\" by \(artist), shown over a picture."
            : "Audio clip of \"\(title)\" by \(artist), shown over the album art."
    }

    var coverAlt: String {
        ownImage == nil ? "Album art for \"\(title)\" by \(artist)." : "Picture for \"\(title)\" by \(artist)."
    }

    /// The thread for a clip and its Share screen draft. Nil when the clip has no video.
    static func make(summary: ClipSummary, draft: ShareDraft) -> ClipThread? {
        guard let video = summary.render(.video) else { return nil }
        let links = summary.clip.caption?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let size = zip(video.width, video.height).map { PixelSize(width: $0, height: $1) }
        return ClipThread(caption: draft.caption.trimmingCharacters(in: .whitespacesAndNewlines),
                          video: AppInfo.fileURL(forLibraryPath: video.path),
                          videoSize: size,
                          reply: draft.addLinks && !links.isEmpty ? links : nil,
                          cover: summary.render(.cover).map { AppInfo.fileURL(forLibraryPath: $0.path) },
                          artist: summary.song.artist,
                          title: summary.song.title,
                          ownImage: summary.style.ownImage?.use)
    }
}

private func zip(_ a: Int?, _ b: Int?) -> (Int, Int)? {
    guard let a, let b, a > 0, b > 0 else { return nil }
    return (a, b)
}

struct PixelSize: Codable, Equatable, Sendable {
    var width: Int
    var height: Int
}

/// A post on a site, as the site identifies it. The IDs are stored as `Post.remoteId` JSON,
/// in the same form as the posted.json log of songpost.py:
/// - Bluesky: {"cid", "uri"}
/// - Mastodon: {"id"}
struct RemotePost: Equatable, Sendable {
    var url: String?
    var ids: [String: String]

    var remoteIdJSON: String? {
        (try? JSONSerialization.data(withJSONObject: ids, options: [.sortedKeys, .withoutEscapingSlashes]))
            .flatMap { String(data: $0, encoding: .utf8) }
    }

    init(url: String?, ids: [String: String]) {
        self.url = url
        self.ids = ids
    }

    /// The remote post of a library record. Nil when the record has no IDs.
    init?(_ post: Post) {
        guard let data = post.remoteId?.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        ids = object.compactMapValues { $0 as? String }
        guard !ids.isEmpty else { return nil }
        url = post.url
    }
}

/// Posts a clip thread to one site, and deletes it.
protocol SitePoster: Sendable {
    var site: SocialSite { get }
    /// Post 1: the caption with the video.
    func postClip(_ thread: ClipThread, progress: @escaping @MainActor @Sendable (String) -> Void) async throws -> RemotePost
    /// Post 2: the reply with the links and the cover.
    func postReply(_ thread: ClipThread, to parent: RemotePost,
                   progress: @escaping @MainActor @Sendable (String) -> Void) async throws -> RemotePost
    func delete(_ post: RemotePost) async throws
}

/// The size of images and videos, and smaller copies of large images.
enum MediaInfo {
    static func imageSize(_ data: Data) -> PixelSize? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int else { return nil }
        let orientation = properties[kCGImagePropertyOrientation] as? Int ?? 1
        // Orientations 5 to 8 turn the image by 90 degrees.
        return orientation >= 5 ? PixelSize(width: height, height: width) : PixelSize(width: width, height: height)
    }

    /// The display size of the video, with its rotation applied.
    static func videoSize(_ url: URL) async -> PixelSize? {
        guard let track = try? await AVURLAsset(url: url).loadTracks(withMediaType: .video).first,
              let (size, transform) = try? await track.load(.naturalSize, .preferredTransform) else { return nil }
        let shown = size.applying(transform)
        let width = Int(abs(shown.width).rounded()), height = Int(abs(shown.height).rounded())
        return width > 0 && height > 0 ? PixelSize(width: width, height: height) : nil
    }

    /// A JPEG copy of the image that is at most `maxBytes`. The image is made smaller step by step.
    /// The original data comes back when it is already small enough.
    static func jpeg(_ data: Data, maxBytes: Int) -> Data? {
        if data.count <= maxBytes { return data }
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        for (pixels, quality) in [(1400, 0.85), (1200, 0.8), (1000, 0.75), (800, 0.7), (600, 0.6)] {
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: pixels,
            ]
            guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
            let output = NSMutableData()
            guard let destination = CGImageDestinationCreateWithData(output, UTType.jpeg.identifier as CFString, 1, nil)
            else { return nil }
            CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
            guard CGImageDestinationFinalize(destination) else { return nil }
            if output.length <= maxBytes { return output as Data }
        }
        return nil
    }
}
