import Foundation
import Testing
@testable import SongClips

/// Make a clip again in another size or style (issue #23).
@Suite("Make again")
struct MakeAgainTests {
    private func summary(sourceId: Int64? = 3, look: String? = nil) -> ClipSummary {
        let clip = Clip(id: 9, songId: 7, sourceId: sourceId, startSeconds: 270, lengthSeconds: 29.9,
                        fadeIn: 0.5, fadeOut: 1.5, look: look)
        return ClipSummary(clip: clip, song: Song(id: 7, artist: "Radiohead", title: "Reckoner"), source: nil,
                           renders: [], posts: [])
    }

    @Test func theDraftIsTheSamePartOfTheSong() throws {
        let draft = try #require(ClipDraft(remaking: summary()))
        #expect(draft == ClipDraft(songId: 7, sourceId: 3, title: "Reckoner", artist: "Radiohead",
                                   startSeconds: 270, lengthSeconds: 29.9, fadeIn: 0.5, fadeOut: 1.5))
    }

    @Test func aClipWithoutASourceCannotBeMadeAgain() {
        #expect(ClipDraft(remaking: summary(sourceId: nil)) == nil)
    }

    @MainActor @Test func theStyleOfTheClipIsKeptAndNotRemembered() throws {
        let database = try AppDatabase.inMemory()
        let style = ClipStyle(format: .square, layout: .vinyl, font: .serif,
                              ownImage: OwnImage(path: "images/A.jpg", name: "a.png", use: .cover))
        let clip = summary(look: style.json)
        let draft = try #require(ClipDraft(remaking: clip))

        let model = MakeModel(draft: draft, database: database, style: clip.style)
        #expect(model.style == style, "The Style screen starts with the look of the clip, with the image")
        #expect(!model.remembersStyle, "A copy does not change the style of the next new clip")
        #expect(MakeModel(draft: draft, database: database).remembersStyle)
    }

    @Test func aCopyInAnotherFormatKeepsTheRestOfTheStyle() {
        var style = summary(look: ClipStyle(layout: .fullBleed, background: .gradient).json).style
        style.format = .square
        #expect(style == ClipStyle(format: .square, layout: .fullBleed, background: .gradient))
        let request = MakeClipRequest(song: Song(id: 7, artist: "A", title: "S"),
                                      source: Source(id: 3, songId: 7, youtubeId: "x", url: "https://youtu.be/x", title: "S"),
                                      startSeconds: 270, lengthSeconds: 30, fadeIn: 0, fadeOut: 0, style: style,
                                      audioFile: nil, outputFolder: URL(filePath: "/tmp/x"))
        #expect(request.style.format.size == (1080, 1080))
    }

    @Test func eachSheetHasItsOwnID() throws {
        let draft = try #require(ClipDraft(remaking: summary()))
        let ids = [LibrarySheet.share(9), .share(10), .makeAgain(draft, ClipStyle(), startsNow: false),
                   .makeAgain(draft, ClipStyle(format: .square), startsNow: true)].map(\.id)
        #expect(Set(ids).count == ids.count)
    }
}
