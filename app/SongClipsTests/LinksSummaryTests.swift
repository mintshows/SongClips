import Foundation
import Testing
@testable import SongClips

/// The summary of the links post in the share sheet (issue #151).
@Suite("Links summary")
struct LinksSummaryTests {
    static let post = """
        ♫ The Verve — Slide Away (2016 Remastered)

        Spotify: https://open.spotify.com/track/1
        Apple Music: https://music.apple.com/us/album/2
        YouTube: https://www.youtube.com/watch?v=3

        """

    @Test func textLinesStayAndTheLinksBecomeServiceNames() {
        let summary = LinksSummary.make(from: Self.post)
        #expect(summary.plainLines == ["♫ The Verve — Slide Away (2016 Remastered)", "", "Spotify · Apple Music · YouTube"])
        #expect(summary.services == ["Spotify", "Apple Music", "YouTube"])
        #expect(summary.links.map(\.url) == [
            "https://open.spotify.com/track/1", "https://music.apple.com/us/album/2", "https://www.youtube.com/watch?v=3",
        ])
    }

    @Test func aBareURLGetsItsHostName() {
        let summary = LinksSummary.make(from: "Song\nhttps://song.link/i/3\nhttps://www.example.test/a\nThanks")
        #expect(summary.services == ["song.link", "example.test"])
        #expect(summary.lines == [.text("Song"), .links, .text("Thanks")])
    }

    @Test func aPostWithoutLinksStaysAsItIs() {
        let summary = LinksSummary.make(from: "Only text\nSee: the album")
        #expect(summary.links.isEmpty)
        #expect(summary.plainLines == ["Only text", "See: the album"])
    }

    @MainActor @Test func theSummaryTextLinksEachServiceName() {
        let text = ShareView.linksSummaryText(Self.post)
        #expect(String(text.characters) == "♫ The Verve — Slide Away (2016 Remastered)\n\nSpotify · Apple Music · YouTube")
        let links = text.runs.compactMap { run in run.link.map { (String(text[run.range].characters), $0.absoluteString) } }
        #expect(links.map(\.0) == ["Spotify", "Apple Music", "YouTube"])
        #expect(links.map(\.1) == [
            "https://open.spotify.com/track/1", "https://music.apple.com/us/album/2", "https://www.youtube.com/watch?v=3",
        ])
    }
}
