import Foundation
import GRDB

/// The library database: ~/Library/Application Support/<bundle id>/library.sqlite
final class AppDatabase: Sendable {
    let writer: any DatabaseWriter

    init(_ writer: any DatabaseWriter) throws {
        self.writer = writer
        try Self.migrator.migrate(writer)
    }

    /// Opens (or creates) the database in Application Support.
    static func openShared() throws -> AppDatabase {
        try FileManager.default.createDirectory(at: AppInfo.supportFolder, withIntermediateDirectories: true)
        var config = Configuration()
        config.foreignKeysEnabled = true
        let pool = try DatabasePool(path: AppInfo.databaseURL.path, configuration: config)
        return try AppDatabase(pool)
    }

    /// An empty database in memory, for tests and previews.
    static func inMemory() throws -> AppDatabase {
        try AppDatabase(DatabaseQueue())
    }

    // MARK: Schema

    static var migrator: DatabaseMigrator {
        var migrator = DatabaseMigrator()
        // Never erase on schema change: the library holds the user's history.

        migrator.registerMigration("v1") { db in
            try db.create(table: "song") { t in
                t.autoIncrementedPrimaryKey("id")
                t.column("artist", .text).notNull()
                t.column("title", .text).notNull()
                t.column("album", .text)
                t.column("year", .text)
                t.column("durationSeconds", .double)
                t.column("artworkURL", .text)
                t.column("itunesTrackId", .integer).indexed()
                t.column("isrc", .text)
                t.column("createdAt", .datetime).notNull()
            }
            try db.create(table: "source") { t in
                t.autoIncrementedPrimaryKey("id")
                t.belongsTo("song", onDelete: .cascade).notNull()
                t.column("youtubeId", .text).notNull().unique()
                t.column("url", .text).notNull()
                t.column("title", .text).notNull()
                t.column("channel", .text)
                t.column("durationSeconds", .double)
                t.column("isLive", .boolean).notNull().defaults(to: false)
                t.column("audioPath", .text)
                t.column("createdAt", .datetime).notNull()
            }
            try db.create(table: "clip") { t in
                t.autoIncrementedPrimaryKey("id")
                t.column("uuid", .text).notNull().unique()
                t.belongsTo("song", onDelete: .cascade).notNull()
                t.belongsTo("source", onDelete: .setNull)
                t.column("startSeconds", .double).notNull()
                t.column("lengthSeconds", .double).notNull()
                t.column("fadeIn", .double).notNull().defaults(to: 0)
                t.column("fadeOut", .double).notNull().defaults(to: 0)
                t.column("look", .text)
                t.column("caption", .text)
                t.column("importedFrom", .text).unique()
                t.column("createdAt", .datetime).notNull().indexed()
            }
            try db.create(table: "render") { t in
                t.autoIncrementedPrimaryKey("id")
                t.belongsTo("clip", onDelete: .cascade).notNull()
                t.column("kind", .text).notNull()
                t.column("format", .text)
                t.column("path", .text).notNull()
                t.column("width", .integer)
                t.column("height", .integer)
                t.column("bytes", .integer)
                t.column("createdAt", .datetime).notNull()
            }
            try db.create(table: "post") { t in
                t.autoIncrementedPrimaryKey("id")
                t.belongsTo("clip", onDelete: .cascade).notNull()
                t.column("platform", .text).notNull()
                t.column("part", .integer).notNull().defaults(to: 1)
                t.column("status", .text).notNull()
                t.column("url", .text)
                t.column("remoteId", .text)
                t.column("error", .text)
                t.column("postedAt", .datetime)
                t.uniqueKey(["clipId", "platform", "part"])
            }
        }
        migrator.registerMigration("v2: clip links") { db in
            // All streaming links found for the clip, as ClipLinks JSON (issue #48).
            try db.alter(table: "clip") { t in t.add(column: "links", .text) }
        }
        migrator.registerMigration("v3: share draft") { db in
            // The Share screen state for the clip, as ShareDraft JSON (issue #13).
            try db.alter(table: "clip") { t in t.add(column: "shareDraft", .text) }
        }
        migrator.registerMigration("v4: saved templates") { db in
            // Looks saved under a name (issue #22). One of them can be the default for new clips.
            try db.create(table: "template") { t in
                t.autoIncrementedPrimaryKey("id")
                t.column("name", .text).notNull().unique(onConflict: .abort)
                t.column("style", .text).notNull()
                t.column("isDefault", .boolean).notNull().defaults(to: false)
                t.column("createdAt", .datetime).notNull()
            }
        }
        migrator.registerMigration("v5: lyrics") { db in
            // The lyrics of a song from LRCLIB, or as the user edited them (issue #24).
            // A row with no text records that LRCLIB had no lyrics, so the app does not ask again.
            try db.create(table: "lyrics") { t in
                t.autoIncrementedPrimaryKey("id")
                t.belongsTo("song", onDelete: .cascade).notNull().unique()
                t.column("lrclibId", .integer)
                t.column("synced", .text)
                t.column("plain", .text)
                t.column("isInstrumental", .boolean).notNull().defaults(to: false)
                t.column("isEdited", .boolean).notNull().defaults(to: false)
                t.column("updatedAt", .datetime).notNull()
            }
        }
        migrator.registerMigration("v6: lyrics timing") { db in
            // Seconds to add to the lyric times for this source, when its intro is longer or
            // shorter than the album version (issue #25).
            try db.alter(table: "source") { t in t.add(column: "lyricsOffset", .double).notNull().defaults(to: 0) }
        }

        return migrator
    }
}

// MARK: - Writes

extension AppDatabase {
    /// Returns the stored song: matched by iTunes track ID, else by artist, title and album.
    @discardableResult
    func saveSong(_ song: Song) throws -> Song {
        try writer.write { db in
            if let existing = try Self.findSong(like: song, in: db) { return existing }
            var song = song
            try song.insert(db)
            return song
        }
    }

    /// Inserts the source, or updates the stored one with the same YouTube ID.
    @discardableResult
    func saveSource(_ source: Source) throws -> Source {
        try writer.write { db in
            var source = source
            if let existing = try Source.filter(Column("youtubeId") == source.youtubeId).fetchOne(db) {
                source.id = existing.id
                source.createdAt = existing.createdAt
                source.audioPath = source.audioPath ?? existing.audioPath
                // Only setLyricsOffset changes the lyrics timing of a source.
                source.lyricsOffset = existing.lyricsOffset
                try source.update(db)
            } else {
                try source.insert(db)
            }
            return source
        }
    }

    /// Sets the lyrics timing of the source: the seconds to add to the lyric times.
    func setLyricsOffset(sourceId: Int64, seconds: Double) throws {
        try writer.write { db in
            _ = try Source.filter(id: sourceId).updateAll(db, Column("lyricsOffset").set(to: seconds))
        }
    }

    @discardableResult
    func insertClip(_ clip: Clip) throws -> Clip {
        try writer.write { db in
            var clip = clip
            try clip.insert(db)
            return clip
        }
    }

    @discardableResult
    func addRender(_ render: Render) throws -> Render {
        try writer.write { db in
            var render = render
            try render.insert(db)
            return render
        }
    }

    /// Inserts a new clip with its renders and posts in one transaction. Their clip IDs are set here.
    @discardableResult
    func insertClip(_ clip: Clip, renders: [Render], posts: [Post] = []) throws -> (clip: Clip, renders: [Render]) {
        try writer.write { db in
            var clip = clip
            try clip.insert(db)
            let saved = try renders.map { render in
                var render = render
                render.clipId = clip.id!
                try render.insert(db)
                return render
            }
            for post in posts {
                var post = post
                post.clipId = clip.id!
                try post.insert(db)
            }
            return (clip, saved)
        }
    }

    /// Saves an edited links post: the clip caption and its links text file.
    func updateCaption(clipId: Int64, caption: String) throws {
        try writer.write { db in
            guard var clip = try Clip.fetchOne(db, id: clipId) else { return }
            clip.caption = caption
            try clip.update(db)
        }
    }

    /// Saves the streaming links found for the clip. The links post text does not change.
    func updateLinks(clipId: Int64, links: ClipLinks) throws {
        try writer.write { db in
            guard var clip = try Clip.fetchOne(db, id: clipId) else { return }
            clip.links = links.json
            try clip.update(db)
        }
    }

    /// Saves the Share screen state of the clip.
    func saveShareDraft(clipId: Int64, draft: ShareDraft) throws {
        try writer.write { db in
            guard var clip = try Clip.fetchOne(db, id: clipId) else { return }
            clip.shareDraft = draft.json
            try clip.update(db)
        }
    }

    /// Records a post that the user made in a browser. An existing record for the site is replaced.
    @discardableResult
    func markPosted(clipId: Int64, site: SocialSite, url: String? = nil, at date: Date = Date()) throws -> Post {
        try savePost(Post(clipId: clipId, platform: site.rawValue, status: .marked, url: url, postedAt: date))
    }

    /// Removes the records that the user made with Mark as Posted. Records of direct posts stay.
    func unmarkPosted(clipId: Int64, site: SocialSite) throws {
        _ = try writer.write { db in
            try Post
                .filter(Column("clipId") == clipId && Column("platform") == site.rawValue)
                .filter(Column("status") == Post.Status.marked.rawValue)
                .deleteAll(db)
        }
    }

    /// Inserts the post, or replaces the stored one for the same clip, site and part.
    @discardableResult
    func savePost(_ post: Post) throws -> Post {
        try writer.write { db in
            var post = post
            if let existing = try Post
                .filter(Column("clipId") == post.clipId && Column("platform") == post.platform && Column("part") == post.part)
                .fetchOne(db) {
                post.id = existing.id
                try post.update(db)
            } else {
                try post.insert(db)
            }
            return post
        }
    }

    /// Removes one post record, for example after the post was deleted on the site.
    func deletePost(id: Int64) throws {
        _ = try writer.write { db in try Post.deleteOne(db, id: id) }
    }

    /// Removes all post records of the clip on the site. The posts on the site do not change.
    func deletePosts(clipId: Int64, site: SocialSite) throws {
        _ = try writer.write { db in
            try Post.filter(Column("clipId") == clipId && Column("platform") == site.rawValue).deleteAll(db)
        }
    }

    /// Saves the style under a name. A template with the same name gets the new style.
    @discardableResult
    func saveTemplate(name: String, style: ClipStyle) throws -> SavedTemplate {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return try writer.write { db in
            if var existing = try SavedTemplate.filter(Column("name") == name).fetchOne(db) {
                existing.style = style.json
                try existing.update(db)
                return existing
            }
            var template = SavedTemplate(name: name, style: style.json)
            try template.insert(db)
            return template
        }
    }

    func renameTemplate(id: Int64, to name: String) throws {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        try writer.write { db in
            _ = try SavedTemplate.filter(id: id).updateAll(db, Column("name").set(to: name))
        }
    }

    func deleteTemplate(id: Int64) throws {
        _ = try writer.write { db in try SavedTemplate.deleteOne(db, id: id) }
    }

    /// Replaces all templates with these records and their IDs, for Undo.
    func replaceTemplates(with templates: [SavedTemplate]) throws {
        try writer.write { db in
            _ = try SavedTemplate.deleteAll(db)
            for var template in templates { try template.insert(db) }
        }
    }

    /// Makes one template the default for new clips. Nil removes the default.
    func setDefaultTemplate(id: Int64?) throws {
        try writer.write { db in
            _ = try SavedTemplate.updateAll(db, Column("isDefault").set(to: false))
            if let id { _ = try SavedTemplate.filter(id: id).updateAll(db, Column("isDefault").set(to: true)) }
        }
    }

    /// Deletes the clip, its renders and its post records. The caller deletes the files.
    func deleteClip(id: Int64) throws {
        _ = try writer.write { db in try Clip.deleteOne(db, id: id) }
    }

    /// Removes the stored lyrics of the song, for Undo.
    func deleteLyrics(songId: Int64) throws {
        _ = try writer.write { db in try SongLyrics.filter(Column("songId") == songId).deleteAll(db) }
    }

    /// Saves the lyrics of the song. The stored lyrics of the song are replaced.
    @discardableResult
    func saveLyrics(_ lyrics: SongLyrics) throws -> SongLyrics {
        try writer.write { db in
            var lyrics = lyrics
            lyrics.id = try SongLyrics.filter(Column("songId") == lyrics.songId).fetchOne(db)?.id
            try lyrics.save(db)
            return lyrics
        }
    }

    private static func findSong(like song: Song, in db: Database) throws -> Song? {
        if let trackId = song.itunesTrackId,
           let match = try Song.filter(Column("itunesTrackId") == trackId).fetchOne(db) {
            return match
        }
        var request = Song
            .filter(Column("artist").collating(.nocase) == song.artist)
            .filter(Column("title").collating(.nocase) == song.title)
        if let album = song.album {
            request = request.filter(Column("album").collating(.nocase) == album)
        } else {
            request = request.filter(Column("album") == nil)
        }
        return try request.fetchOne(db)
    }
}

// MARK: - Reads

extension AppDatabase {
    /// Newest first.
    static let clipSummaries = Clip
        .including(required: Clip.song)
        .including(optional: Clip.source)
        .including(all: Clip.renders)
        .including(all: Clip.posts)
        .order(Column("createdAt").desc, Column("id").desc)
        .asRequest(of: ClipSummary.self)

    func clipSummaries() throws -> [ClipSummary] {
        try writer.read { db in try Self.clipSummaries.fetchAll(db) }
    }

    /// The clip summaries now, then again after each change to the library.
    func observeClipSummaries() -> AsyncValueObservation<[ClipSummary]> {
        ValueObservation
            .tracking { db in try Self.clipSummaries.fetchAll(db) }
            .values(in: writer)
    }

    /// One clip summary now, then again after each change. Nil after the clip is deleted.
    func observeClipSummary(id: Int64) -> AsyncValueObservation<ClipSummary?> {
        ValueObservation
            .tracking { db in try Self.clipSummaries.filter(Column("id") == id).fetchOne(db) }
            .values(in: writer)
    }

    func clipSummary(id: Int64) throws -> ClipSummary? {
        try writer.read { db in try Self.clipSummaries.filter(Column("id") == id).fetchOne(db) }
    }

    /// The saved templates, by name.
    func templates() throws -> [SavedTemplate] {
        try writer.read { db in
            try SavedTemplate.order(Column("name").collating(.localizedCaseInsensitiveCompare)).fetchAll(db)
        }
    }

    func defaultTemplate() throws -> SavedTemplate? {
        try writer.read { db in try SavedTemplate.filter(Column("isDefault") == true).fetchOne(db) }
    }

    /// The stored lyrics of the song. Nil when the app did not look for them yet.
    func lyrics(songId: Int64) throws -> SongLyrics? {
        try writer.read { db in try SongLyrics.filter(Column("songId") == songId).fetchOne(db) }
    }

    func song(id: Int64) throws -> Song? {
        try writer.read { db in try Song.fetchOne(db, id: id) }
    }

    func source(id: Int64) throws -> Source? {
        try writer.read { db in try Source.fetchOne(db, id: id) }
    }

    func source(youtubeId: String) throws -> Source? {
        try writer.read { db in try Source.filter(Column("youtubeId") == youtubeId).fetchOne(db) }
    }

    /// True when a clip was already imported from this file.
    func isImported(_ path: String) throws -> Bool {
        try writer.read { db in try Clip.filter(Column("importedFrom") == path).fetchCount(db) > 0 }
    }
}
