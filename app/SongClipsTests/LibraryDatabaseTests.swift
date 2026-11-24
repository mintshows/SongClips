import Foundation
import Testing
@testable import SongClips

@Suite("Library database")
struct LibraryDatabaseTests {
    let db: AppDatabase

    init() throws {
        db = try AppDatabase.inMemory()
    }

    private func makeSong(trackId: Int64? = 1109715168, album: String? = "In Rainbows") -> Song {
        Song(artist: "Radiohead", title: "Weird Fishes / Arpeggi", album: album, year: "2007",
             durationSeconds: 318.2, itunesTrackId: trackId)
    }

    private func makeClip(songId: Int64, sourceId: Int64? = nil) -> Clip {
        Clip(songId: songId, sourceId: sourceId, startSeconds: 90, lengthSeconds: 30)
    }

    @Test func saveSongReusesTheSameTrack() throws {
        let first = try db.saveSong(makeSong())
        let second = try db.saveSong(makeSong())
        #expect(first.id != nil)
        #expect(first.id == second.id)
    }

    @Test func saveSongMatchesByNameWithoutTrackId() throws {
        let first = try db.saveSong(makeSong(trackId: nil))
        var other = makeSong(trackId: nil)
        other.artist = "radiohead"   // case does not matter
        #expect(try db.saveSong(other).id == first.id)
        #expect(try db.saveSong(makeSong(trackId: nil, album: "Live")).id != first.id)
    }

    @Test func saveSourceUpdatesByYouTubeIdAndKeepsCachedAudio() throws {
        let song = try db.saveSong(makeSong())
        var source = Source(songId: song.id!, youtubeId: "V_Ydoe4Q-Gg", url: "https://www.youtube.com/watch?v=V_Ydoe4Q-Gg",
                            title: "Weird Fishes", durationSeconds: 318, audioPath: "cache/audio/V_Ydoe4Q-Gg.m4a")
        let saved = try db.saveSource(source)
        source.title = "Weird Fishes / Arpeggi"
        source.audioPath = nil
        let updated = try db.saveSource(source)
        #expect(updated.id == saved.id)
        #expect(updated.title == "Weird Fishes / Arpeggi")
        #expect(updated.audioPath == "cache/audio/V_Ydoe4Q-Gg.m4a")
    }

    @Test func clipSummaryIncludesSongRendersAndPosts() throws {
        let song = try db.saveSong(makeSong())
        let clip = try db.insertClip(makeClip(songId: song.id!))
        try db.addRender(Render(clipId: clip.id!, kind: .video, format: "9:16", path: "\(clip.folderPath)/clip.mp4"))
        try db.addRender(Render(clipId: clip.id!, kind: .cover, path: "\(clip.folderPath)/cover.jpg"))

        var summaries = try db.clipSummaries()
        #expect(summaries.count == 1)
        #expect(summaries[0].song.title == "Weird Fishes / Arpeggi")
        #expect(summaries[0].render(.video, format: "9:16") != nil)
        #expect(summaries[0].postState == .notPosted)

        try db.savePost(Post(clipId: clip.id!, platform: "bluesky", part: 1, status: .posted))
        try db.savePost(Post(clipId: clip.id!, platform: "mastodon", part: 1, status: .marked))
        summaries = try db.clipSummaries()
        #expect(summaries[0].postState == .posted(sites: 2))

        try db.savePost(Post(clipId: clip.id!, platform: "bluesky", part: 2, status: .failed, error: "timeout"))
        #expect(try db.clipSummaries()[0].postState == .needsAttention)
    }

    @Test func savePostReplacesTheSamePart() throws {
        let song = try db.saveSong(makeSong())
        let clip = try db.insertClip(makeClip(songId: song.id!))
        try db.savePost(Post(clipId: clip.id!, platform: "bluesky", part: 2, status: .failed, error: "timeout"))
        try db.savePost(Post(clipId: clip.id!, platform: "bluesky", part: 2, status: .posted, url: "https://bsky.app/x"))
        let posts = try db.clipSummaries()[0].posts
        #expect(posts.count == 1)
        #expect(posts[0].status == .posted)
    }

    @Test func clipSummariesAreNewestFirst() throws {
        let song = try db.saveSong(makeSong())
        var old = makeClip(songId: song.id!)
        old.createdAt = Date(timeIntervalSinceNow: -3600)
        try db.insertClip(old)
        let new = try db.insertClip(makeClip(songId: song.id!))
        #expect(try db.clipSummaries().first?.clip.id == new.id)
    }

    @Test func deleteClipRemovesRendersAndPosts() throws {
        let song = try db.saveSong(makeSong())
        let clip = try db.insertClip(makeClip(songId: song.id!))
        try db.addRender(Render(clipId: clip.id!, kind: .video, path: "x.mp4"))
        try db.savePost(Post(clipId: clip.id!, platform: "bluesky", status: .posted))
        try db.deleteClip(id: clip.id!)
        #expect(try db.clipSummaries().isEmpty)
    }

    @Test func importedPathIsRemembered() throws {
        let song = try db.saveSong(makeSong())
        var clip = makeClip(songId: song.id!)
        clip.importedFrom = "/old/Radiohead - Weird Fishes (1m30s).mp4"
        try db.insertClip(clip)
        #expect(try db.isImported("/old/Radiohead - Weird Fishes (1m30s).mp4"))
        #expect(try !db.isImported("/old/other.mp4"))
    }
}
