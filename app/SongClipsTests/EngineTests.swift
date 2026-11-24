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

    @Test func parsesProgressLines() {
        let event = PythonEngine.event(from: #"{"type": "progress", "step": "render", "message": "rendering"}"#)
        #expect(event == EngineEvent(type: "progress", step: "render", message: "rendering"))
        let plain = PythonEngine.event(from: "Traceback (most recent call last):")
        #expect(plain.type == "log")
        #expect(plain.message == "Traceback (most recent call last):")
    }
}

/// These run the real Python script from the app bundle. They need no network.
@Suite("Engine process")
struct EngineProcessTests {
    @Test func scriptShipsInTheApp() {
        #expect(PythonEngine.scriptURL != nil)
    }

    @Test func returnsStdout() async throws {
        let data = try await PythonEngine.run(["--help"])
        #expect(String(decoding: data, as: UTF8.self).contains("usage:"))
    }

    @Test func reportsTheErrorMessage() async {
        await #expect {
            try await PythonEngine.run(["--sources", "--", "only-one-name"])
        } throws: { error in
            (error as? EngineError)?.message.contains("--sources needs") == true
        }
    }

    @Test func cancellationStopsTheProcess() async {
        // A search that would take a long time; it is cancelled at once.
        let task = Task { try await PythonEngine.run(["--search-songs=radiohead"]) }
        task.cancel()
        let result = await task.result
        #expect(throws: CancellationError.self) { try result.get() }
    }
}
