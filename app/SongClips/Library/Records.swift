import Foundation
import GRDB

// The library tables. See AppDatabase.migrator for the schema.
// File paths in the database are relative to AppInfo.supportFolder.

/// A song from the iTunes catalog (or from video metadata for a pasted URL).
struct Song: Codable, Sendable, Identifiable, Equatable, FetchableRecord, MutablePersistableRecord {
    var id: Int64?
    var artist: String
    var title: String
    var album: String?
    var year: String?
    var durationSeconds: Double?
    var artworkURL: String?
    var itunesTrackId: Int64?
    var isrc: String?
    var createdAt = Date()

    static let sources = hasMany(Source.self)
    static let clips = hasMany(Clip.self)

    mutating func didInsert(_ inserted: InsertionSuccess) { id = inserted.rowID }
}

/// A YouTube video that gives the audio for a song.
struct Source: Codable, Sendable, Identifiable, Equatable, FetchableRecord, MutablePersistableRecord {
    var id: Int64?
    var songId: Int64
    var youtubeId: String
    var url: String
    var title: String
    var channel: String?
    var durationSeconds: Double?
    var isLive = false
    /// The whole song audio in the cache, when downloaded.
    var audioPath: String?
    var createdAt = Date()
    /// The seconds to add to the lyric times, when the intro of this video is longer (more than 0)
    /// or shorter (less than 0) than the album version (issue #25).
    var lyricsOffset: Double = 0

    static let song = belongsTo(Song.self)

    mutating func didInsert(_ inserted: InsertionSuccess) { id = inserted.rowID }
}

/// The recipe for one clip. The app can render it again from these values.
struct Clip: Codable, Sendable, Identifiable, Equatable, FetchableRecord, MutablePersistableRecord {
    var id: Int64?
    /// Folder name under clips/.
    var uuid = UUID().uuidString
    var songId: Int64
    var sourceId: Int64?
    var startSeconds: Double
    var lengthSeconds: Double
    var fadeIn: Double = 0
    var fadeOut: Double = 0
    /// Template and lyric settings as JSON (M3, M4).
    var look: String?
    /// The links post text (the reply with the streaming links). People can edit it.
    var caption: String?
    /// All streaming links found for the song, as ClipLinks JSON. Nil for clips made before issue #48.
    var links: String?
    /// The Share screen state (caption, sites), as ShareDraft JSON. Nil until the screen is used.
    var shareDraft: String?
    /// Original file path for clips imported from the old scripts (issue #9).
    var importedFrom: String?
    var createdAt = Date()

    static let song = belongsTo(Song.self)
    static let source = belongsTo(Source.self)
    static let renders = hasMany(Render.self)
    static let posts = hasMany(Post.self)

    var folderPath: String { "clips/\(uuid)" }

    mutating func didInsert(_ inserted: InsertionSuccess) { id = inserted.rowID }
}

/// A look saved under a name (issue #22). Applied to a clip, it keeps the format of the clip.
struct SavedTemplate: Codable, Sendable, Identifiable, Equatable, Hashable, FetchableRecord, MutablePersistableRecord {
    static let databaseTableName = "template"

    var id: Int64?
    var name: String
    /// The ClipStyle JSON. Its format is not used.
    var style: String
    /// New clips start with the default template.
    var isDefault = false
    var createdAt = Date()

    mutating func didInsert(_ inserted: InsertionSuccess) { id = inserted.rowID }

    var clipStyle: ClipStyle { ClipStyle(json: style) ?? ClipStyle() }

    /// The look of the template with the format of `current`.
    func applied(to current: ClipStyle) -> ClipStyle {
        var applied = clipStyle
        applied.format = current.format
        return applied
    }

    /// True when `current` has the look of the template.
    func matches(_ current: ClipStyle) -> Bool { applied(to: current) == current }
}

/// The lyrics of a song (issue #24): from LRCLIB, or as the user edited them.
struct SongLyrics: Codable, Sendable, Identifiable, Equatable, FetchableRecord, MutablePersistableRecord {
    static let databaseTableName = "lyrics"

    var id: Int64?
    var songId: Int64
    /// The track on LRCLIB. Nil when LRCLIB had no lyrics, or after an edit.
    var lrclibId: Int64?
    /// The lyrics as LRC text, with a time on each line. Nil when no times are known.
    var synced: String?
    /// The lyrics without times.
    var plain: String?
    var isInstrumental = false
    /// True after the user changed the text. The app then keeps the text and does not look it up again.
    var isEdited = false
    var updatedAt = Date()

    mutating func didInsert(_ inserted: InsertionSuccess) { id = inserted.rowID }

    /// The timed lines. Empty when the lyrics have no times.
    var lines: [LyricLine] { LRC.parse(synced ?? "") }
    var isSynced: Bool { !lines.isEmpty }
    var hasText: Bool { isSynced || !(plain ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    /// The text to edit: the LRC text when the lyrics have times, else the plain text.
    var editableText: String { isSynced ? (synced ?? "") : (plain ?? "") }

    /// The lyrics of a track from LRCLIB. Nil `track` records that LRCLIB had none.
    init(songId: Int64, track: LRCLibClient.Track?, at date: Date = Date()) {
        self.songId = songId
        lrclibId = track?.id
        synced = track?.hasSynced == true ? track?.syncedLyrics : nil
        plain = track?.hasPlain == true ? track?.plainLyrics : nil
        isInstrumental = track?.instrumental ?? false
        updatedAt = date
    }

    /// Lyrics that the user typed or edited. Text with times on its lines is kept as LRC text.
    init(songId: Int64, editedText text: String, at date: Date = Date()) {
        self.songId = songId
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let lines = LRC.parse(text)
        synced = lines.isEmpty ? nil : text
        plain = lines.isEmpty ? (text.isEmpty ? nil : text) : lines.plainText
        isEdited = true
        updatedAt = date
    }
}

/// A file made from a clip: a video in one format, the cover image, or the links text.
struct Render: Codable, Sendable, Identifiable, Equatable, FetchableRecord, MutablePersistableRecord {
    enum Kind: String, Codable, Sendable, DatabaseValueConvertible {
        case video, cover, links
    }

    var id: Int64?
    var clipId: Int64
    var kind: Kind
    /// "9:16", "1:1", ... for videos.
    var format: String?
    var path: String
    var width: Int?
    var height: Int?
    var bytes: Int64?
    var createdAt = Date()

    static let clip = belongsTo(Clip.self)

    mutating func didInsert(_ inserted: InsertionSuccess) { id = inserted.rowID }
}

/// One post on one site. A thread has part 1 (the clip) and part 2 (the reply with links).
struct Post: Codable, Sendable, Identifiable, Equatable, FetchableRecord, MutablePersistableRecord {
    enum Status: String, Codable, Sendable, DatabaseValueConvertible {
        /// Posted through the site's API.
        case posted
        /// Posted in a browser tab and marked as posted by the user.
        case marked
        case pending
        case failed
    }

    var id: Int64?
    var clipId: Int64
    /// "bluesky", "mastodon", "threads", "x", "facebook", "instagram", "tiktok".
    var platform: String
    var part = 1
    var status: Status
    var url: String?
    /// Site-specific IDs as JSON (for example the Bluesky uri and cid), for replies and delete.
    var remoteId: String?
    var error: String?
    var postedAt: Date?

    /// The address of the post, only when it is a web page (http or https with a host). An address
    /// from an old log or from Mark as Posted can be anything, and "View Post" must not open a
    /// file or another app (#189).
    var webURL: URL? { url.flatMap(Self.webURL(from:)) }

    static func webURL(from text: String) -> URL? {
        guard let url = URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines)),
              let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http",
              let host = url.host(), !host.isEmpty else { return nil }
        return url
    }

    static let clip = belongsTo(Clip.self)

    mutating func didInsert(_ inserted: InsertionSuccess) { id = inserted.rowID }
}

/// A clip with everything the Library screen shows.
struct ClipSummary: Decodable, Sendable, Equatable, FetchableRecord {
    enum PostState: Equatable, Sendable {
        case notPosted
        case posted(sites: Int)
        case needsAttention
    }

    var clip: Clip
    var song: Song
    var source: Source?
    var renders: [Render]
    var posts: [Post]

    /// The record of the first post on a site, if any.
    func post(on site: SocialSite) -> Post? {
        posts.filter { $0.platform == site.rawValue }.min { $0.part < $1.part }
    }

    /// The records of all parts of the thread on a site, part 1 first.
    func posts(on site: SocialSite) -> [Post] {
        posts.filter { $0.platform == site.rawValue }.sorted { $0.part < $1.part }
    }

    /// A failed post, or a post that did not finish, needs attention.
    var postState: PostState {
        if posts.contains(where: { $0.status == .failed || $0.status == .pending }) { return .needsAttention }
        let sites = Set(posts.filter { $0.status == .posted || $0.status == .marked }.map(\.platform))
        return sites.isEmpty ? .notPosted : .posted(sites: sites.count)
    }

    func render(_ kind: Render.Kind, format: String? = nil) -> Render? {
        renders.first { $0.kind == kind && (format == nil || $0.format == format) }
    }

    /// The video format from the clip look, for example "9:16".
    var format: String? {
        guard let look = clip.look?.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: look) as? [String: Any] else {
            return render(.video)?.format
        }
        return object["format"] as? String ?? render(.video)?.format
    }

    /// The look of the clip. Clips made before issue #20 have only a format, so they get the
    /// default look in that format.
    var style: ClipStyle {
        ClipStyle(json: clip.look) ?? ClipStyle(format: format.flatMap(ClipFormat.init(rawValue:)) ?? .vertical)
    }

    /// Width divided by height of the video, 9:16 when it is not known.
    var aspectRatio: CGFloat {
        format.flatMap(ClipFormat.init(rawValue:))?.aspectRatio ?? 9.0 / 16.0
    }
}
