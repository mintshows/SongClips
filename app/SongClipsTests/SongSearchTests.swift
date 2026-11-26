import Foundation
import Testing
@testable import SongClips

/// The Swift ranking and name parsing give the same results as songclip.py. The expected
/// results come from tools/search_parity.py, which runs the Python functions.
@Suite("Search parity with songclip.py")
struct SearchParityTests {
    struct ParityData: Decodable, Sendable {
        struct Ranking: Decodable, Sendable {
            struct Expected: Decodable, Sendable {
                var id: String
                var score: Double
                var live: Bool
                var badges: [SourceResult.Badge]
            }
            var artist: String
            var song: String
            var albumSeconds: Double
            var entries: [VideoEntry]
            var expected: [Expected]
        }
        struct Name: Decodable, Sendable {
            var video: VideoEntry
            var artist: String
            var song: String
        }
        var rankings: [Ranking]
        var names: [Name]
    }

    static let data = try! JSONDecoder().decode(ParityData.self, from: Data(searchParityJSON.utf8))

    @Test(arguments: data.rankings.indices)
    func rankingMatchesPython(index: Int) {
        let ranking = Self.data.rankings[index]
        let ranked = SourceRanking.ranked(ranking.entries, artist: ranking.artist, song: ranking.song,
                                          albumSeconds: ranking.albumSeconds)
        #expect(ranked.map(\.youtubeId) == ranking.expected.map(\.id))
        for (source, expected) in zip(ranked, ranking.expected) {
            #expect(source.score == expected.score, "\(expected.id)")
            #expect(source.badges == expected.badges, "\(expected.id)")
            #expect(SourceRanking.isLive(source.title ?? "") == expected.live, "\(expected.id)")
        }
        #expect(ranked.filter(\.best).map(\.youtubeId) == [ranking.expected.first?.id])
    }

    @Test(arguments: data.names.indices)
    func namesMatchPython(index: Int) {
        let name = Self.data.names[index]
        let found = SourceRanking.names(from: name.video)
        #expect(found.artist == name.artist, "\(name.video.title ?? "")")
        #expect(found.song == name.song, "\(name.video.title ?? "")")
    }
}

/// A YouTube client with fixed answers. No test runs yt-dlp.
final class FakeYouTube: YouTubeClient, @unchecked Sendable {
    private let lock = NSLock()
    private var searches: [String] = []
    var results: [String: Result<[VideoEntry], any Error>]
    var videos: [String: VideoEntry]

    init(results: [String: Result<[VideoEntry], any Error>] = [:], videos: [String: VideoEntry] = [:]) {
        self.results = results
        self.videos = videos
    }

    var queries: [String] { lock.withLock { searches } }

    func search(_ query: String, count: Int) async throws -> [VideoEntry] {
        lock.withLock { searches.append(query) }
        return try (results[query] ?? .success([])).get()
    }

    func video(_ link: String) async throws -> VideoEntry {
        guard let video = videos[link] else { throw EngineError(message: "Video unavailable") }
        return video
    }
}

@Suite("Song search")
struct SongSearchTests {
    static func video(_ id: String, _ title: String, channel: String = "Someone", duration: Double? = 200) -> VideoEntry {
        VideoEntry(id: id, title: title, channel: channel, duration: duration)
    }

    @Test func songsComeFromITunesOneForEachArtistTitleAndAlbum() async throws {
        let body = """
        {"resultCount": 4, "results": [
          {"artistName": "Radiohead", "trackName": "Nude", "collectionName": "In Rainbows",
           "releaseDate": "2007-10-10T07:00:00Z", "trackTimeMillis": 255000, "trackId": 11,
           "artworkUrl100": "https://is1.mzstatic.com/a/100x100bb.jpg", "trackViewUrl": "https://music.apple.com/x"},
          {"artistName": "RADIOHEAD", "trackName": "Nude!", "collectionName": "In Rainbows", "trackId": 12},
          {"artistName": "Radiohead", "trackName": "Nude", "collectionName": "In Rainbows (Disk 2)", "trackId": 13},
          {"wrapperType": "audiobook", "collectionName": "No artist or track"}
        ]}
        """
        let http = FakeHTTP(["/search": [(200, body)]])
        let search = SongSearch(http: http, youtube: FakeYouTube())

        let songs = try await search.songs(matching: "radiohead nude + more")

        #expect(songs.map(\.trackId) == [11, 13])
        #expect(songs[0].year == "2007")
        #expect(songs[0].seconds == 255)
        #expect(songs[0].artwork == "https://is1.mzstatic.com/a/600x600bb.jpg")
        #expect(songs[0].url == "https://music.apple.com/x")
        #expect(songs[1].year == "")
        #expect(songs[1].seconds == 0)
        let request = try #require(http.requests.first)
        let items = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems ?? []
        #expect(items.first { $0.name == "term" }?.value == "radiohead nude + more")
        #expect(items.first { $0.name == "limit" }?.value == "40")
        #expect(items.first { $0.name == "entity" }?.value == "song")
        #expect(request.url!.absoluteString.contains("%2B"))
        #expect(request.value(forHTTPHeaderField: "User-Agent") == "SongClips/1.0")
    }

    @Test func songsStopAtTheLimit() async throws {
        let tracks = (1...30).map { #"{"artistName": "A", "trackName": "Song \#($0)", "trackId": \#($0)}"# }
        let http = FakeHTTP(["/search": [(200, #"{"results": [\#(tracks.joined(separator: ","))]}"#)]])
        let songs = try await SongSearch(http: http, youtube: FakeYouTube()).songs(matching: "a", limit: 10)
        #expect(songs.count == 10)
    }

    @Test func anITunesErrorIsAnError() async {
        let http = FakeHTTP(["/search": [(503, "busy")]])
        await #expect(throws: HTTPError.self) {
            try await SongSearch(http: http, youtube: FakeYouTube()).songs(matching: "a")
        }
    }

    @Test func sourcesJoinBothSearchesAndRankThem() async throws {
        let youtube = FakeYouTube(results: [
            "Artist - Song": .success([Self.video("live", "Artist - Song (Live at KEXP)", duration: 260),
                                       Self.video("studio", "Artist - Song", duration: 241)]),
            "Artist Song official audio": .success([Self.video("studio", "Artist - Song", duration: 241),
                                                    Self.video("audio", "Song", channel: "Artist - Topic", duration: 240)]),
        ])
        let http = FakeHTTP([:])
        let song = SearchSong(artist: "Artist", song: "Song", seconds: 240)

        let response = try await SongSearch(http: http, youtube: youtube).sources(for: song)

        #expect(youtube.queries == ["Artist - Song", "Artist Song official audio"])
        #expect(response.albumSeconds == 240)
        #expect(response.sources.map(\.youtubeId) == ["audio", "studio", "live"])
        #expect(response.sources[0].best)
        #expect(response.sources[0].url == "https://www.youtube.com/watch?v=audio")
        #expect(response.sources[2].isLive)
        #expect(http.requests.isEmpty, "The song has a length, so no iTunes lookup is necessary.")
    }

    @Test func sourcesGetTheAlbumLengthFromITunesWhenTheSongHasNone() async throws {
        let lookup = #"{"results": [{"wrapperType": "track", "trackId": 7, "artistName": "Artist", "trackName": "Song", "trackTimeMillis": 241000}]}"#
        let http = FakeHTTP(["/lookup": [(200, lookup)]])
        let youtube = FakeYouTube(results: ["Artist - Song": .success([Self.video("v", "Artist - Song", duration: 241)])])
        let song = SearchSong(artist: "Artist", song: "Song", trackId: 7)

        let response = try await SongSearch(http: http, youtube: youtube).sources(for: song)

        #expect(response.albumSeconds == 241)
        #expect(response.sources.first?.badges.contains(.init(label: "Length matches album", kind: .good)) == true)
    }

    @Test func oneFailedSearchIsNotAnError() async throws {
        let youtube = FakeYouTube(results: [
            "Artist - Song": .failure(EngineError(message: "HTTP Error 429")),
            "Artist Song official audio": .success([Self.video("v", "Artist - Song")]),
        ])
        let response = try await SongSearch(http: FakeHTTP([:]), youtube: youtube)
            .sources(for: SearchSong(artist: "Artist", song: "Song", seconds: 200))
        #expect(response.sources.map(\.youtubeId) == ["v"])
    }

    @Test func twoFailedSearchesShowTheError() async {
        let youtube = FakeYouTube(results: [
            "Artist - Song": .failure(EngineError(message: "HTTP Error 429")),
            "Artist Song official audio": .failure(EngineError(message: "HTTP Error 429")),
        ])
        await #expect(throws: EngineError.self) {
            try await SongSearch(http: FakeHTTP([:]), youtube: youtube)
                .sources(for: SearchSong(artist: "Artist", song: "Song", seconds: 200))
        }
    }

    @Test func aPastedLinkGivesTheNamesFromTheVideo() async throws {
        let link = "https://youtu.be/abc123"
        let video = VideoEntry(id: "abc123", title: "Phoebe Bridgers - Motion Sickness (Live on KEXP)", channel: "KEXP",
                               duration: 280, webpageURL: "https://www.youtube.com/watch?v=abc123")
        let search = SongSearch(http: FakeHTTP([:]), youtube: FakeYouTube(videos: [link: video]))

        let response = try await search.lookUp(link: link)
        let (song, source) = response.asSongAndSource

        #expect(response.artist == "Phoebe Bridgers")
        #expect(response.song == "Motion Sickness")
        #expect(response.live)
        #expect(song.fromLink)
        #expect(song.seconds == 280)
        #expect(source.url == "https://www.youtube.com/watch?v=abc123")
        #expect(source.youtubeId == "abc123")
        #expect(source.isLive)
    }

    @Test func ytDLPGetsTheQueryAndTheLinkAfterTheEndOfOptions() {
        #expect(YTDLPClient.searchArguments("-Artist - Song", count: 8)
                == ["--flat-playlist", "-J", "--no-warnings", "--", "ytsearch8:-Artist - Song"])
        #expect(YTDLPClient.videoArguments("-x") == ["-J", "--no-warnings", "--no-playlist", "--", "-x"])
        #expect(YTDLPClient.plainError("ERROR: [youtube] abc: Video unavailable") == "[youtube] abc: Video unavailable")
    }

    @Test func aPlusInAQueryIsEscaped() {
        let url = URL(string: "https://example.com/search")!.with(["term": "a+b & c"])
        #expect(url.absoluteString == "https://example.com/search?term=a%2Bb%20%26%20c")
    }
}
