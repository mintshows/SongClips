import CoreSpotlight
import Foundation
import Testing
@testable import SongClips

/// Shortcuts, Spotlight and the Services menu (issue #73).
@Suite("System features") @MainActor
struct SystemFeaturesTests {
    private func summary(id: Int64 = 7, caption: String? = "Weird Fishes / Arpeggi – Radiohead\nhttps://song.link/x") -> ClipSummary {
        var clip = Clip(id: id, songId: 1, startSeconds: 270, lengthSeconds: 30)
        clip.caption = caption
        return ClipSummary(clip: clip, song: Song(id: 1, artist: "Radiohead", title: "Weird Fishes / Arpeggi", album: "In Rainbows"),
                           source: nil, renders: [Render(clipId: id, kind: .cover, format: nil, path: "clips/A/cover.jpg")], posts: [])
    }

    // MARK: Spotlight

    @Test func aSpotlightResultGivesBackItsClip() {
        #expect(SpotlightIndex.clipID(from: SpotlightIndex.identifier(for: 42)) == 42)
        #expect(SpotlightIndex.clipID(from: "something-else") == nil)
    }

    @Test func theSpotlightItemHasTheSongTheArtistAndTheLinksPost() throws {
        let item = try #require(SpotlightIndex.item(for: summary()))
        #expect(item.uniqueIdentifier == "clip-7")
        #expect(item.domainIdentifier == SpotlightIndex.domain)
        let attributes = item.attributeSet
        #expect(attributes.title == "Weird Fishes / Arpeggi")
        #expect(attributes.artist == "Radiohead")
        #expect(attributes.album == "In Rainbows")
        #expect(attributes.comment?.contains("song.link") == true)
        #expect(attributes.thumbnailURL?.lastPathComponent == "cover.jpg")
    }

    @Test func testsDoNotChangeTheSpotlightIndex() {
        #expect(!SpotlightIndex.isEnabled)
    }

    // MARK: Services

    @Test func theServiceUsesTheFirstLineOfTheSelection() {
        #expect(SongClipsServices.searchText(from: "\n  Weird Fishes Radiohead  \nsecond line") == "Weird Fishes Radiohead")
        #expect(SongClipsServices.searchText(from: "https://youtu.be/abc") == "https://youtu.be/abc")
        #expect(SongClipsServices.searchText(from: " \n\t") == nil)
        #expect(SongClipsServices.searchText(from: String(repeating: "a", count: 500))?.count == 200)
    }

    // MARK: Shortcuts

    @Test func theClipQueryFindsClipsByTextAndID() async throws {
        let database = try AppDatabase.inMemory()
        for title in ["Weird Fishes / Arpeggi", "Carry the Zero"] {
            let song = try database.saveSong(Song(artist: "Artist", title: title))
            _ = try database.insertClip(Clip(songId: song.id!, startSeconds: 0, lengthSeconds: 15), renders: [])
        }
        let previous = AppServices.shared.database
        AppServices.shared.database = database
        defer { AppServices.shared.database = previous }

        let query = ClipQuery()
        let found = try await query.entities(matching: "carry")
        #expect(found.map(\.title) == ["Carry the Zero"])
        let again = try await query.entities(for: found.map(\.id))
        #expect(again.map(\.title) == ["Carry the Zero"])
        let suggested = try await query.suggestedEntities()
        #expect(suggested.count == 2)
    }

    @Test func everyFormatHasAShortcutsName() {
        for format in ClipFormat.allCases {
            #expect(ClipFormat.caseDisplayRepresentations[format] != nil, "\(format)")
        }
    }
}
