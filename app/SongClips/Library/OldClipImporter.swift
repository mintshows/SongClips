import AppKit
import AVFoundation
import Foundation

/// Imports the clips that the Python scripts saved in iCloud Drive/SocialSongClips/<date>/.
/// It copies the files into the library and never changes the original files.
struct OldClipImporter: Sendable {
    struct Report: Sendable, Equatable {
        var imported = 0
        /// Clips that were already in the library.
        var skipped = 0
        /// Files that could not be imported, with the reason.
        var failures: [String] = []
    }

    /// iCloud Drive/SocialSongClips
    static var defaultFolder: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appending(path: "Library/Mobile Documents/com~apple~CloudDocs/SocialSongClips", directoryHint: .isDirectory)
    }

    var database: AppDatabase
    var folder: URL = Self.defaultFolder
    var supportFolder: URL = AppInfo.supportFolder

    /// The .mp4 files in the date folders, oldest folder first.
    func videoFiles() -> [URL] {
        let fm = FileManager.default
        guard let days = try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isDirectoryKey],
                                                      options: .skipsHiddenFiles) else { return [] }
        return days
            .filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
            .flatMap { day in
                ((try? fm.contentsOfDirectory(at: day, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? [])
                    .filter { $0.pathExtension.lowercased() == "mp4" }
                    .sorted { $0.lastPathComponent < $1.lastPathComponent }
            }
    }

    /// The .mp4 files that are not in the library yet: the clips that an import would add.
    func newVideoFiles() -> [URL] {
        videoFiles().filter { (try? database.isImported($0.path)) != true }
    }

    func run() async -> Report {
        var report = Report()
        for video in videoFiles() {
            do {
                if try database.isImported(video.path) {
                    report.skipped += 1
                } else {
                    try await importClip(video)
                    report.imported += 1
                }
            } catch {
                report.failures.append("\(video.lastPathComponent): \(error.localizedDescription)")
            }
        }
        return report
    }

    // MARK: One clip

    private func importClip(_ video: URL) async throws {
        let base = video.deletingPathExtension()
        let name = OldClipName(fileName: video.deletingPathExtension().lastPathComponent)
        let linksURL = base.appendingPathExtension("txt")
        let coverURL = base.appendingPathExtension("jpg")
        let logURL = base.appendingPathExtension("posted.json")
        let linksText = (try? String(contentsOf: linksURL, encoding: .utf8))?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let links = linksText.map(OldLinksText.init(text:))

        guard let artist = links?.artist ?? name?.artist, let title = links?.title ?? name?.title else {
            throw EngineError(message: "The file name does not show the artist and song.")
        }
        let media = await Self.mediaInfo(video)
        let fm = FileManager.default
        let created = (try? video.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? Date()

        // Records
        let song = try database.saveSong(Song(artist: artist, title: title))
        var sourceId: Int64?
        if let youtube = links?.youtubeURL, let videoID = LinkLookupResponse.videoID(from: youtube) {
            if let existing = try database.source(youtubeId: videoID) {
                sourceId = existing.id
            } else {
                sourceId = try database.saveSource(Source(
                    songId: song.id!, youtubeId: videoID, url: youtube, title: "\(artist) – \(title)",
                    isLive: name?.isLive ?? false)).id
            }
        }
        let format = media.size.map { $0.width == $0.height ? ClipFormat.square : .vertical } ?? .vertical
        var clip = Clip(songId: song.id!, sourceId: sourceId,
                        startSeconds: name?.startSeconds ?? 0,
                        lengthSeconds: media.duration ?? name?.lengthSeconds ?? 30,
                        look: ClipStyle(format: format).json,
                        caption: linksText, importedFrom: video.path)
        clip.links = linksText.flatMap { ClipLinks(parsing: $0).json }
        clip.createdAt = created

        // Files: copies in clips/<uuid>/, with the original names.
        let clipFolder = supportFolder.appending(path: clip.folderPath, directoryHint: .isDirectory)
        try fm.createDirectory(at: clipFolder, withIntermediateDirectories: true)
        do {
            var renders: [Render] = []
            for (kind, source) in [(Render.Kind.video, video), (.cover, coverURL), (.links, linksURL)]
            where fm.fileExists(atPath: source.path) {
                let copy = clipFolder.appending(path: source.lastPathComponent)
                try fm.copyItem(at: source, to: copy)
                let bytes = MadeClip.fileSize(copy)
                renders.append(Render(
                    clipId: 0, kind: kind, format: kind == .video ? format.rawValue : nil,
                    path: "\(clip.folderPath)/\(source.lastPathComponent)",
                    width: kind == .video ? media.size?.width : nil,
                    height: kind == .video ? media.size?.height : nil, bytes: bytes))
            }
            if !fm.fileExists(atPath: coverURL.path) {
                // Some old clips have no cover image. A frame of the video shows the same artwork.
                let frame = clipFolder.appending(path: coverURL.lastPathComponent)
                if await Self.saveFrame(of: video, to: frame) {
                    renders.append(Render(clipId: 0, kind: .cover, path: "\(clip.folderPath)/\(frame.lastPathComponent)",
                                          bytes: MadeClip.fileSize(frame)))
                }
            }
            let posts = (try? Data(contentsOf: logURL)).map(OldPostLog.posts(from:)) ?? []
            try database.insertClip(clip, renders: renders, posts: posts)
        } catch {
            try? fm.removeItem(at: clipFolder)
            throw error
        }
    }

    /// Saves the frame at 1 second as a JPEG. False when the video cannot be read.
    static func saveFrame(of video: URL, to file: URL) async -> Bool {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: video))
        generator.appliesPreferredTrackTransform = true
        guard let image = try? await generator.image(at: CMTime(seconds: 1, preferredTimescale: 600)).image else {
            return false
        }
        let rep = NSBitmapImageRep(cgImage: image)
        guard let data = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.9]) else { return false }
        return (try? data.write(to: file)) != nil
    }

    /// The video length and size. Nil values when the file cannot be read.
    static func mediaInfo(_ url: URL) async -> (duration: Double?, size: (width: Int, height: Int)?) {
        let asset = AVURLAsset(url: url)
        let duration = try? await asset.load(.duration).seconds
        var size: (Int, Int)?
        if let track = try? await asset.loadTracks(withMediaType: .video).first,
           let natural = try? await track.load(.naturalSize) {
            size = (Int(abs(natural.width).rounded()), Int(abs(natural.height).rounded()))
        }
        return (duration.flatMap { $0.isFinite && $0 > 0 ? ($0 * 100).rounded() / 100 : nil }, size)
    }
}

/// "The Verve - Slide Away (3m02s, 60s)" or "Khruangbin - Maria También (1m00s, live)".
/// songclip.py names files "<artist> - <song> (<start>[, <length>s][, live])".
struct OldClipName: Equatable {
    var artist: String
    var title: String
    var startSeconds: Double
    var lengthSeconds: Double?
    var isLive: Bool

    init?(fileName: String) {
        guard let match = fileName.wholeMatch(of: /(.+?) - (.+) \((\d+)m(\d{2})s(?:, (\d+)s)?(, live)?\)/) else {
            return nil
        }
        artist = String(match.1)
        title = String(match.2)
        startSeconds = Double(Int(match.3)! * 60 + Int(match.4)!)
        lengthSeconds = match.5.flatMap { Double($0) } ?? 30
        isLive = match.6 != nil
    }
}

/// The links file from songlinks.py: "🎵 Artist — Song", then "Service: url" lines.
struct OldLinksText: Equatable {
    var artist: String?
    var title: String?
    var youtubeURL: String?

    init(text: String) {
        let lines = text.split(separator: "\n", omittingEmptySubsequences: true).map(String.init)
        if let first = lines.first {
            let heading = first.drop { !($0.isLetter || $0.isNumber) }
            if let range = heading.range(of: " — ") {
                artist = String(heading[..<range.lowerBound]).trimmingCharacters(in: .whitespaces)
                title = String(heading[range.upperBound...]).trimmingCharacters(in: .whitespaces)
            }
        }
        youtubeURL = lines.first { $0.hasPrefix("YouTube: ") }
            .map { String($0.dropFirst("YouTube: ".count)).trimmingCharacters(in: .whitespaces) }
    }
}

/// The "<clip>.posted.json" log from songpost.py:
/// {"mastodon": {"posts": [{"id", "url"}, …], "posted_at": "…", "error": "…"}, "bluesky": {…}}
enum OldPostLog {
    static func posts(from data: Data) -> [Post] {
        guard let log = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [] }
        var result: [Post] = []
        for platform in log.keys.sorted() {
            guard let entry = log[platform] as? [String: Any] else { continue }
            let postedAt = (entry["posted_at"] as? String).flatMap(parseDate)
            let posts = entry["posts"] as? [[String: Any]] ?? []
            for (index, post) in posts.enumerated() {
                var remote = post
                remote.removeValue(forKey: "url")
                let remoteId = (try? JSONSerialization.data(withJSONObject: remote, options: [.sortedKeys, .withoutEscapingSlashes]))
                    .flatMap { String(data: $0, encoding: .utf8) }
                result.append(Post(clipId: 0, platform: platform, part: index + 1, status: .posted,
                                   url: post["url"] as? String, remoteId: remoteId, postedAt: postedAt))
            }
            if let error = entry["error"] as? String, posts.count < 2 {
                result.append(Post(clipId: 0, platform: platform, part: posts.count + 1, status: .failed, error: error))
            }
        }
        return result
    }

    /// "2026-11-18T02:26:46.091696Z", with or without fractions of a second.
    static func parseDate(_ text: String) -> Date? {
        let trimmed = text.replacing(/\.\d+/, with: "")
        return try? Date(trimmed, strategy: .iso8601)
    }
}
