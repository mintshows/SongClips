import Foundation
import Testing
@testable import SongClips

@Suite("Engine output")
struct EngineDecodingTests {
    @Test func decodesSongSearch() throws {
        let json = """
        {"songs": [
          {"artist": "Radiohead", "song": "Weird Fishes / Arpeggi", "album": "In Rainbows", "year": "2007",
           "seconds": 318.187, "artwork": "https://example.com/600x600bb.jpg", "trackId": 1109715168,
           "url": "https://music.apple.com/us/album/x"},
          {"artist": "Someone", "song": "Untitled", "album": null, "year": "", "seconds": 0,
           "artwork": "", "trackId": null, "url": null}
        ]}
        """
        let songs = try JSONDecoder().decode(SongSearchResponse.self, from: Data(json.utf8)).songs
        #expect(songs.count == 2)
        #expect(songs[0].details == "Radiohead · In Rainbows · 2007")
        #expect(songs[0].artworkURL != nil)
        #expect(songs[1].artworkURL == nil)
        #expect(songs[1].details == "Someone")
        #expect(songs[0].id != songs[1].id)
        #expect(!songs[0].fromLink)
    }

    @Test func decodesSources() throws {
        let json = """
        {"artist": "Radiohead", "song": "Weird Fishes", "album_seconds": 318.187, "sources": [
          {"id": "V_Ydoe4Q-Gg", "url": "https://www.youtube.com/watch?v=V_Ydoe4Q-Gg", "title": "Weird Fishes",
           "channel": "noah2413", "duration": 318, "score": 100.0, "best": true,
           "badges": [{"label": "Length matches album", "kind": "good"}]},
          {"id": "ejdZEe4Rd0o", "url": "https://www.youtube.com/watch?v=ejdZEe4Rd0o", "title": null,
           "channel": null, "duration": null, "score": 90.0, "best": false,
           "badges": [{"label": "Live", "kind": "warn"}]}
        ]}
        """
        let response = try JSONDecoder().decode(SourcesResponse.self, from: Data(json.utf8))
        #expect(response.albumSeconds == 318.187)
        #expect(response.sources[0].best)
        #expect(response.sources[0].id == "V_Ydoe4Q-Gg")
        #expect(!response.sources[0].isLive)
        #expect(response.sources[1].isLive)
        #expect(response.sources[1].displayTitle == "https://www.youtube.com/watch?v=ejdZEe4Rd0o")
    }

    @Test func linkLookupBecomesSongAndSource() throws {
        let json = """
        {"match": {"title": "Weird Fishes (Live)", "channel": "Radiohead", "url": "https://www.youtube.com/watch?v=ejdZEe4Rd0o",
                   "duration": 341}, "alternates": [], "start": "0:00", "clip_seconds": 30.0,
         "artist": "Radiohead", "song": "Weird Fishes", "live": true}
        """
        let (song, source) = try JSONDecoder().decode(LinkLookupResponse.self, from: Data(json.utf8)).asSongAndSource
        #expect(song.fromLink)
        #expect(song.artist == "Radiohead")
        #expect(source.youtubeId == "ejdZEe4Rd0o")
        #expect(source.isLive)
    }

    @Test(arguments: [
        ("https://www.youtube.com/watch?v=abc123&t=10", "abc123"),
        ("https://youtu.be/xyz789", "xyz789"),
        ("https://www.youtube.com/shorts/sh0rt", "sh0rt"),
    ])
    func videoIDFromLink(link: String, expected: String) {
        #expect(LinkLookupResponse.videoID(from: link) == expected)
    }

    @Test func formatsTime() {
        #expect(formatTime(318.187) == "5:18")
        #expect(formatTime(59.6) == "1:00")
        #expect(formatTime(nil) == "")
    }

    /// The end of the timeline ruler and the length of the source use one rule (D4).
    @Test func formatsDurationsRoundedDown() {
        #expect(formatDuration(497.6) == "8:17", "Not 8:18: the ruler ends at 8:17")
        #expect(formatDuration(497.0) == "8:17")
        #expect(formatDuration(59.99) == "0:59")
        #expect(formatDuration(0) == "0:00")
        #expect(formatDuration(nil) == "")
        #expect(formatDuration(.nan) == "")
    }

    @Test func theSourceLengthIsTheLoadedAudioLength() {
        #expect(EditorView.sourceLength(audio: 497.6, listed: 498) == 497.6,
                "The loaded audio is the length that the ruler shows")
        #expect(EditorView.sourceLength(audio: 0, listed: 498) == 498, "Before the audio loads")
        #expect(EditorView.sourceLength(audio: 0, listed: nil) == nil)
        #expect(formatDuration(EditorView.sourceLength(audio: 497.6, listed: 498)) == formatDuration(497.6))
    }
}
