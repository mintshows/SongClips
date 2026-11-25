import Foundation
import Testing
@testable import SongClips

/// The streaming links finder (issue #18), ported from songlinks.py. All requests go to
/// `FakeHTTP`. The expected values of the text helpers come from the Python functions.
@Suite("Song links")
struct SongLinksTests {
    /// Keeps what the finder logs and each pause.
    final class Record: @unchecked Sendable {
        private let lock = NSLock()
        private var _notes: [String] = []
        private var _pauses: [Duration] = []
        var notes: [String] { lock.withLock { _notes } }
        var pauses: [Duration] { lock.withLock { _pauses } }
        func note(_ text: String) { lock.withLock { _notes.append(text) } }
        func pause(_ duration: Duration) { lock.withLock { _pauses.append(duration) } }
    }

    private func finder(_ http: FakeHTTP, spotify: SpotifyCredentials? = nil, record: Record = Record()) -> SongLinkFinder {
        SongLinkFinder(http: http, spotify: spotify, pause: { record.pause($0) }, log: { record.note($0) })
    }

    private static func json(_ object: Any) -> String {
        String(decoding: try! JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .withoutEscapingSlashes]),
               as: UTF8.self)
    }

    /// A song.link page with its data in the `__NEXT_DATA__` script, as on the real site.
    static func songlinkPage(_ pageUrl: String, _ links: [(String, String)]) -> String {
        let data: [String: Any] = ["props": ["pageProps": ["pageData": [
            "pageUrl": pageUrl,
            "sections": [["links": links.map { ["platform": $0.0, "url": $0.1] }]],
        ]]]]
        return "<html><head></head><body><script id=\"__NEXT_DATA__\" type=\"application/json\">\n\(json(data))\n</script></body></html>"
    }

    // MARK: Text helpers

    @Test func textHelpersGiveThePythonResults() {
        #expect(SongLinkFinder.norm("Beyoncé & Jay-Z") == "beyonce   jay z")
        #expect(SongLinkFinder.matchKey("Weird Fishes/ Arpeggi") == "weird fishes arpeggi")
        #expect(SongLinkFinder.matchKey("Song (Remastered 2011)", dropBrackets: true) == "song")
        #expect(SongLinkFinder.albumMatch("The Bends", "Bends (Deluxe)"))
        #expect(SongLinkFinder.albumMatch("OK Computer", nil), "As in Python, no album counts as a match")
        #expect(!SongLinkFinder.albumMatch("OK Computer", "Kid A"))
        #expect(!SongLinkFinder.albumMatch(nil, "x"))
        #expect(SongLinkFinder.cleanURL("https://geo.music.apple.com/us/album/x/1?i=2&at=1000l&ct=y&app=music#frag")
                == "https://music.apple.com/us/album/x/1?i=2")
        #expect(SongLinkFinder.cleanURL("https://tidal.com/browse/track/123?u") == "https://tidal.com/browse/track/123")
        #expect(SongLinkFinder.pathEscaped("Sigur Rós Hoppípolla/ & more") == "Sigur%20R%C3%B3s%20Hopp%C3%ADpolla/%20%26%20more")
        #expect(SongLinkFinder.lastPathPart("https://open.spotify.com/track/abc?si=x") == "abc")
        #expect(SongLinkFinder.lastPathPart("https://open.spotify.com/track/abc/") == "abc")
    }

    @Test func aSonglinkPageGivesItsAddressAndTheKnownServices() {
        let html = Self.songlinkPage("https://song.link/s/abc", [
            ("spotify", "https://open.spotify.com/track/abc"),
            ("napster", "https://napster.com/x"),
            ("amazonMusic", "https://music.amazon.com/albums/X?trackAsin=Y&do=play"),
            ("spotify", "https://open.spotify.com/track/other"),
        ])
        let (page, links) = SongLinkFinder.parseSonglinkPage(html)
        #expect(page == "https://song.link/s/abc")
        #expect(links.map(\.0) == [.spotify, .amazonMusic], "Unknown services are left out, and the first link of a service stays")
        #expect(links.map(\.1) == ["https://open.spotify.com/track/abc", "https://music.amazon.com/albums/X?trackAsin=Y"])
        #expect(SongLinkFinder.parseSonglinkPage("<html>No data</html>").page == nil)
    }

    // MARK: Finder

    static func allSources() -> [String: [FakeHTTP.Reply]] {
        [
            "itunes.apple.com/lookup": [(200, json(["results": [[
                "wrapperType": "track", "trackId": 1109715167, "artistName": "Radiohead", "trackName": "Reckoner",
                "collectionName": "In Rainbows", "trackTimeMillis": 290000,
                "trackViewUrl": "https://music.apple.com/us/album/reckoner/1109714933?i=1109715167&uo=4",
            ]]]))],
            "song.link/i/1109715167": [(200, songlinkPage("https://song.link/i/1109715167", [
                ("appleMusic", "https://geo.music.apple.com/us/album/other?i=1&at=x"),
                ("tidal", "https://tidal.com/browse/track/9?u"),
            ]))],
            "api.deezer.com/search": [(200, json(["data": [
                ["id": 1, "title": "Reckoner (Live)", "duration": 400, "link": "https://www.deezer.com/track/1",
                 "artist": ["name": "Radiohead"], "album": ["title": "Live"]],
                ["id": 2, "title": "Reckoner", "duration": 290, "link": "https://www.deezer.com/track/2",
                 "artist": ["name": "Radiohead"], "album": ["title": "In Rainbows"]],
            ]]))],
            "api.deezer.com/track/2": [(200, json(["id": 2, "link": "https://www.deezer.com/track/2", "isrc": "GBAYE0700650"]))],
            "musicbrainz.org/ws/2/isrc/GBAYE0700650": [(200, json(["recordings": [["relations": [
                ["url": ["resource": "https://open.spotify.com/track/abc"]],
                ["url": ["resource": "https://www.discogs.com/x"]],
            ]]]]))],
            "song.link/s/abc": [(200, songlinkPage("https://song.link/s/abc", [
                ("spotify", "https://open.spotify.com/track/abc"),
                ("amazonMusic", "https://music.amazon.com/albums/X?trackAsin=Y&do=play"),
                ("pandora", "https://www.pandora.com/artist/radiohead/reckoner"),
            ]))],
            "bandcamp.com/api/bcsearch_public_api/1/autocomplete_elastic": [(200, json(["auto": ["results": [
                ["type": "t", "band_name": "Radiohead", "name": "Reckoner",
                 "item_url_path": "https://someone.bandcamp.com/track/reckoner", "album_name": "Covers"],
                ["type": "t", "band_name": "Radiohead", "name": "Reckoner",
                 "item_url_path": "https://radiohead.bandcamp.com/track/reckoner?from=search", "album_name": "Other"],
            ]]]))],
        ]
    }

    @Test func findsTheLinksOfEachSource() async throws {
        let http = FakeHTTP(Self.allSources())
        let record = Record()
        let query = SongLinkQuery(artist: "Radiohead", title: "Reckoner", album: "In Rainbows", itunesTrackId: 1109715167,
                                  youtubeURL: "https://www.youtube.com/watch?v=abc123")
        let links = try await finder(http, record: record).find(query)

        #expect(links.urls == [
            .appleMusic: "https://music.apple.com/us/album/reckoner/1109714933?i=1109715167",
            .tidal: "https://tidal.com/browse/track/9",
            .deezer: "https://www.deezer.com/track/2",
            .spotify: "https://open.spotify.com/track/abc",
            .amazonMusic: "https://music.amazon.com/albums/X?trackAsin=Y",
            .pandora: "https://www.pandora.com/artist/radiohead/reckoner",
            .bandcamp: "https://radiohead.bandcamp.com/track/reckoner",
            .youtube: "https://www.youtube.com/watch?v=abc123",
            .youtubeMusic: "https://music.youtube.com/watch?v=abc123",
        ])
        #expect(links.searchFallbacks.isEmpty)
        #expect(links.songlink == "https://song.link/s/abc", "The Spotify page lists the most services")
        #expect(links.isrc == "GBAYE0700650")
        #expect(record.notes.isEmpty)
        #expect(record.pauses == [.seconds(1)], "One second before MusicBrainz")

        let musicBrainz = try #require(http.requests(to: "musicbrainz.org/ws/2/isrc/GBAYE0700650").first)
        #expect(musicBrainz.value(forHTTPHeaderField: "User-Agent") == "SongClips/1.0")
        #expect(musicBrainz.value(forHTTPHeaderField: "Accept") == "application/json")
        #expect(http.requests(to: "song.link/s/abc").first?.value(forHTTPHeaderField: "User-Agent") == SongLinkFinder.browserAgent)
        let search = try #require(http.requests(to: "bandcamp.com/api/bcsearch_public_api/1/autocomplete_elastic").first)
        #expect(search.jsonBody?["search_text"] as? String == "Radiohead Reckoner")
        #expect(search.jsonBody?["fan_id"] is NSNull)

        let engine = links.engineLinks
        #expect(engine.links["appleMusic"] == links.urls[.appleMusic])
        #expect(links.clipLinks.url(for: .songlink) == "https://song.link/s/abc")
    }

    @Test func withoutAnswersTheClipGetsSearchLinks() async throws {
        let record = Record()
        let query = SongLinkQuery(artist: "Sigur Rós", title: "Hoppípolla", youtubeURL: "https://youtu.be/xyz")
        let links = try await finder(FakeHTTP([:]), record: record).find(query)
        #expect(links.urls == [
            .spotify: "https://open.spotify.com/search/Sigur%20R%C3%B3s%20Hopp%C3%ADpolla",
            .appleMusic: "https://music.apple.com/us/search?term=Sigur%20R%C3%B3s%20Hopp%C3%ADpolla",
            .youtube: "https://www.youtube.com/watch?v=xyz",
            .youtubeMusic: "https://music.youtube.com/watch?v=xyz",
        ])
        #expect(links.searchFallbacks == [.spotify, .appleMusic])
        #expect(links.songlink == nil)
        #expect(links.clipLinks.urls.keys.sorted { $0.rawValue < $1.rawValue } == [.youtube, .youtubeMusic],
                "Search links do not count as found links")
        #expect(record.notes.contains { $0.hasPrefix("Deezer failed") })
    }

    @Test func musicBrainzIsAskedAgainWhenItIsBusy() async throws {
        let http = FakeHTTP([
            "api.deezer.com/search": [(200, Self.json(["data": [
                ["id": 7, "title": "S", "artist": ["name": "A"], "link": "https://www.deezer.com/track/7"],
            ]]))],
            "api.deezer.com/track/7": [(200, Self.json(["id": 7, "isrc": "X1"]))],
            "musicbrainz.org/ws/2/isrc/X1": [
                (503, ""),
                (200, Self.json(["recordings": [["relations": [["url": ["resource": "https://tidal.com/browse/track/5"]]]]]])),
            ],
        ])
        let record = Record()
        let links = try await finder(http, record: record).find(SongLinkQuery(artist: "A", title: "S"))
        #expect(links.urls[.tidal] == "https://tidal.com/browse/track/5")
        #expect(links.urls[.deezer] == "https://www.deezer.com/track/7", "The track link of the search result stays")
        #expect(http.requests(to: "musicbrainz.org/ws/2/isrc/X1").count == 2)
        #expect(record.pauses == [.seconds(1), .milliseconds(1500)])
    }

    @Test func theSpotifyAppFindsAMissingSpotifyLink() async throws {
        let http = FakeHTTP([
            "accounts.spotify.com/api/token": [(200, #"{"access_token":"tok","token_type":"Bearer"}"#)],
            "api.spotify.com/v1/search": [(200, Self.json(["tracks": ["items": [
                ["external_urls": ["spotify": "https://open.spotify.com/track/zzz?si=1"]],
            ]]]))],
        ])
        let spotify = SpotifyCredentials(clientId: "id", clientSecret: "secret")
        let links = try await finder(http, spotify: spotify).find(SongLinkQuery(artist: "A", title: "S"))
        #expect(links.urls[.spotify] == "https://open.spotify.com/track/zzz")
        #expect(!links.searchFallbacks.contains(.spotify))

        let token = try #require(http.requests(to: "accounts.spotify.com/api/token").first)
        #expect(token.value(forHTTPHeaderField: "Authorization") == "Basic " + Data("id:secret".utf8).base64EncodedString())
        #expect(token.httpBody == Data("grant_type=client_credentials".utf8))
        let search = try #require(http.requests(to: "api.spotify.com/v1/search").first?.url)
        let q = URLComponents(url: search, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "q" }?.value
        #expect(q == #"track:"S" artist:"A""#, "Without an ISRC, the app searches by name")
        #expect(http.requests(to: "song.link/s/zzz").count == 1, "The Spotify song.link page is read too")
    }

    @Test func withoutATrackIDTheSearchPrefersTheAlbum() async throws {
        let http = FakeHTTP([
            "itunes.apple.com/search": [(200, Self.json(["results": [
                ["trackId": 5, "artistName": "Radiohead", "trackName": "Reckoner", "collectionName": "Reckoner - Single"],
                ["trackId": 6, "artistName": "Radiohead", "trackName": "Reckoner", "collectionName": "In Rainbows"],
                ["trackId": 7, "artistName": "Someone", "trackName": "Reckoner", "collectionName": "In Rainbows"],
            ]]))],
        ])
        let track = await finder(http).itunesTrack(SongLinkQuery(artist: "Radiohead", title: "Reckoner", album: "In Rainbows"))
        #expect(track?.trackId == 6)
        #expect(http.requests(to: "itunes.apple.com/search").count == 1, "The first search found the album")
    }

    @Test func bandcampNeedsTheArtistPageOrTheAlbum() async throws {
        func result(_ url: String, band: String = "A", name: String = "S", album: String = "Other") -> [String: Any] {
            ["type": "t", "band_name": band, "name": name, "item_url_path": url, "album_name": album]
        }
        let http = FakeHTTP(["bandcamp.com/api/bcsearch_public_api/1/autocomplete_elastic": [(200, Self.json(["auto": ["results": [
            result("https://covers.bandcamp.com/track/s"),
            result("https://a.bandcamp.com/track/s-live", name: "S Live"),
            result("https://label.bandcamp.com/track/s", album: "The Album"),
        ]]]))]])
        let url = await finder(http).bandcamp(artist: "A", title: "S", album: "The Album (Deluxe)")
        #expect(url == "https://label.bandcamp.com/track/s")
    }
}
