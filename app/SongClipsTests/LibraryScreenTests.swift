import Foundation
import Testing
@testable import SongClips

@Suite("Library screen")
struct LibraryScreenTests {
    private func summary(posts: [Post.Status] = [], look: String? = nil,
                         title: String = "Weird Fishes / Arpeggi", album: String? = "In Rainbows") -> ClipSummary {
        let song = Song(id: 1, artist: "Radiohead", title: title, album: album)
        let clip = Clip(id: 1, songId: 1, startSeconds: 270, lengthSeconds: 30, look: look)
        let records = posts.enumerated().map { index, status in
            Post(clipId: 1, platform: ["bluesky", "mastodon", "x"][index], status: status)
        }
        return ClipSummary(clip: clip, song: song, source: nil,
                           renders: [Render(clipId: 1, kind: .video, format: "1:1", path: "clips/A/a.mp4")],
                           posts: records)
    }

    @Test func filtersFollowThePostState() {
        let notPosted = summary()
        let posted = summary(posts: [.posted, .marked])
        let failed = summary(posts: [.posted, .failed])
        #expect(LibraryFilter.all.includes(failed))
        #expect(LibraryFilter.notPosted.includes(notPosted))
        #expect(!LibraryFilter.notPosted.includes(posted))
        #expect(LibraryFilter.posted.includes(posted))
        #expect(!LibraryFilter.posted.includes(failed))
        #expect(LibraryFilter.needsAttention.includes(failed))
    }

    @Test func formatGroupsFollowTheLookOrTheVideo() {
        // An old clip has no look: its group comes from the format of its video, 1:1 here.
        let old = summary()
        #expect(LibraryFilter.format(.square).includes(old))
        #expect(!LibraryFilter.format(.vertical).includes(old))
        // A clip with a look: its group comes from the look.
        let wide = summary(look: ClipStyle(format: .landscape).json)
        #expect(LibraryFilter.format(.landscape).includes(wide))
        #expect(!LibraryFilter.format(.square).includes(wide))
    }

    @Test func theSidebarListsPostStatesThenFormats() {
        #expect(LibraryFilter.postStates.map(\.title) == ["All Clips", "Not Posted", "Posted", "Needs Attention"])
        #expect(LibraryFilter.formats.map(\.title) == ["Vertical 9:16", "Portrait 4:5", "Square 1:1", "Wide 16:9"])
        #expect(Set(LibraryFilter.postStates + LibraryFilter.formats).count == 8, "Each group has its own sidebar tag")
    }

    @Test func theSubtitleCountsTheClipsOfTheGroup() {
        #expect(LibraryFilter.countText(0) == "No clips")
        #expect(LibraryFilter.countText(1) == "1 clip")
        #expect(LibraryFilter.countText(10) == "10 clips")
    }

    @Test func postStateText() {
        #expect(summary().postStateText == "Not posted")
        #expect(summary(posts: [.posted]).postStateText == "Posted on 1 site")
        #expect(summary(posts: [.posted, .marked]).postStateText == "Posted on 2 sites")
        #expect(summary(posts: [.failed]).postStateText == "Needs attention")
    }

    @Test func searchMatchesEveryWordInAnyField() {
        let clip = summary()
        #expect(clip.matches(search: ""))
        #expect(clip.matches(search: "  "))
        #expect(clip.matches(search: "radiohead"))
        #expect(clip.matches(search: "weird rainbows"))
        #expect(clip.matches(search: "ARPEGGI"))
        #expect(!clip.matches(search: "weird reckoner"))
    }

    @Test func formatComesFromTheLookThenTheVideo() {
        #expect(summary(look: #"{"format":"9:16"}"#).format == "9:16")
        #expect(summary(look: nil).format == "1:1")
        #expect(summary(look: "not json").format == "1:1")
    }

    @Test func summariesIncludeTheSource() throws {
        let db = try AppDatabase.inMemory()
        let song = try db.saveSong(Song(artist: "Radiohead", title: "Reckoner"))
        let source = try db.saveSource(Source(songId: song.id!, youtubeId: "abc", url: "https://youtu.be/abc",
                                              title: "Reckoner (Official)", channel: "Radiohead"))
        try db.insertClip(Clip(songId: song.id!, sourceId: source.id, startSeconds: 0, lengthSeconds: 30))
        try db.insertClip(Clip(songId: song.id!, startSeconds: 0, lengthSeconds: 15))
        let summaries = try db.clipSummaries()
        #expect(summaries.compactMap(\.source?.channel) == ["Radiohead"])
    }

    @Test @MainActor func modelFollowsTheDatabase() async throws {
        let db = try AppDatabase.inMemory()
        let model = LibraryModel(database: db)
        let observing = Task { await model.observe() }
        defer { observing.cancel() }

        let song = try db.saveSong(Song(artist: "Radiohead", title: "Reckoner"))
        let clip = try db.insertClip(Clip(songId: song.id!, startSeconds: 0, lengthSeconds: 30))
        try await waitUntil { model.summaries.count == 1 }

        model.selectedClipID = clip.id
        #expect(model.selected?.clip.id == clip.id)
        model.searchText = "nothing like this"
        #expect(model.visible.isEmpty)
        model.searchText = ""
        #expect(model.count(for: .notPosted) == 1)

        try db.deleteClip(id: clip.id!)
        try await waitUntil { model.summaries.isEmpty }
        #expect(model.selectedClipID == nil)
    }

    @Test func rangeTextTellsApartTheClipsOfOneSong() {
        #expect(summary().clip.rangeText() == "4:30–5:00")
        #expect(summary().clip.rangeText(separator: " to ") == "4:30 to 5:00")
        let early = Clip(id: 2, songId: 1, startSeconds: 5.4, lengthSeconds: 15, look: nil)
        #expect(early.rangeText() == "0:05–0:20")
        let long = Clip(id: 3, songId: 1, startSeconds: 3599.6, lengthSeconds: 60, look: nil)
        #expect(long.rangeText() == "60:00–61:00")
    }

    @Test func previewHeightIsLimitedByThePane() {
        // A 700-point pane gives the video 315 points, so the title and the posts stay in view.
        #expect(ClipDetailView.previewHeightLimit(maximum: 420, paneHeight: 700, fraction: 0.45) == 315)
        // A tall pane: the maximum applies.
        #expect(ClipDetailView.previewHeightLimit(maximum: 420, paneHeight: 1400, fraction: 0.45) == 420)
        // No fraction, or a pane height that is not known yet: the maximum applies.
        #expect(ClipDetailView.previewHeightLimit(maximum: 560, paneHeight: 700, fraction: nil) == 560)
        #expect(ClipDetailView.previewHeightLimit(maximum: 420, paneHeight: 0, fraction: 0.45) == 420)
    }

    @MainActor
    private func waitUntil(_ condition: @MainActor () -> Bool) async throws {
        for _ in 0..<200 where !condition() {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(condition())
    }
}
