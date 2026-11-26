import Foundation

/// Finds the lyrics of a song on LRCLIB (lrclib.net), a free and open lyrics database (issue #24).
/// It needs no account and no key.
struct LRCLibClient: Sendable {
    var http: any HTTPClient
    var base = URL(string: "https://lrclib.net/api")!

    /// The client of the app.
    static func app() -> LRCLibClient { LRCLibClient(http: URLSessionHTTPClient()) }

    /// LRCLIB matches a track when its length is within 2 seconds. Some sources differ a little
    /// more, so a search result is accepted within this many seconds.
    static let lengthTolerance = 3.0

    /// A track from LRCLIB.
    struct Track: Decodable, Sendable, Equatable {
        var id: Int64
        var trackName: String
        var artistName: String
        var albumName: String?
        var duration: Double?
        var instrumental: Bool
        var plainLyrics: String?
        var syncedLyrics: String?

        var hasSynced: Bool { syncedLyrics.map { LRC.isSynced($0) } ?? false }
        var hasPlain: Bool { !(plainLyrics ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    /// The best track for the song, or nil when LRCLIB has none.
    ///
    /// 1. The exact match by artist, title, album and length (`/api/get`), when the length is known.
    /// 2. A search by artist and title (`/api/search`), when the exact match has no synced lyrics.
    ///    The search tries the title without parts such as "(Remastered 2011)" too.
    ///
    /// Synced lyrics come before plain lyrics. A network error throws.
    func lookup(artist: String, title: String, album: String?, seconds: Double?) async throws -> Track? {
        var exact: Track?
        if let seconds, seconds > 0 {
            var items = ["artist_name": artist, "track_name": title, "duration": String(Int(seconds.rounded()))]
            if let album, !album.isEmpty { items["album_name"] = album }
            exact = try await get(base.appending(path: "get").with(items), as: Track.self)
            if let exact, exact.hasSynced || exact.instrumental { return exact }
        }

        var titles = [title]
        let shorter = Self.cleanTitle(title)
        if shorter != title, !shorter.isEmpty { titles.append(shorter) }
        var candidates: [Track] = []
        for name in titles {
            let url = base.appending(path: "search").with(["artist_name": artist, "track_name": name])
            candidates = try await get(url, as: [Track].self) ?? []
            if candidates.contains(where: \.hasSynced) { break }
        }
        if let best = Self.best(of: candidates, album: album, seconds: seconds, synced: true) { return best }
        if let exact { return exact }
        return Self.best(of: candidates, album: album, seconds: seconds, synced: false)
    }

    /// The best search result with synced lyrics (or with plain lyrics when `synced` is false).
    /// When the length is known, a result must be within `lengthTolerance` seconds.
    static func best(of tracks: [Track], album: String?, seconds: Double?, synced: Bool) -> Track? {
        let usable = tracks.filter { track in
            guard synced ? track.hasSynced : (track.hasPlain || track.instrumental) else { return false }
            guard let seconds, seconds > 0, let duration = track.duration else { return true }
            return abs(duration - seconds) <= lengthTolerance
        }
        // Order: same album first, then the nearest length, then the order of LRCLIB.
        func key(_ item: (offset: Int, element: Track)) -> (Int, Double, Int) {
            let track = item.element
            let albumMatch = SongLinkFinder.albumMatch(album, track.albumName) ? 0 : 1
            let distance = seconds.flatMap { s in track.duration.map { abs($0 - s) } } ?? 0
            return (albumMatch, distance, item.offset)
        }
        return usable.enumerated().min { key($0) < key($1) }?.element
    }

    /// "Song (Remastered 2011)" -> "Song". "Song - Live at X" -> "Song". Parts in brackets that
    /// tell the version are removed. Other parts in brackets stay.
    static func cleanTitle(_ title: String) -> String {
        let words = "remaster|live|version|edit|mono|stereo|mix|deluxe|bonus|acoustic|demo|feat|ft\\.|with "
        guard let brackets = try? Regex("\\s*[(\\[][^)\\]]*(?:\(words))[^)\\]]*[)\\]]").ignoresCase(),
              let dash = try? Regex("\\s+-\\s+[^-]*(?:\(words)).*$").ignoresCase() else { return title }
        return title.replacing(brackets, with: "").replacing(dash, with: "")
            .trimmingCharacters(in: .whitespaces)
    }

    /// The decoded reply. Nil for HTTP 404, which LRCLIB sends when it has no track.
    private func get<T: Decodable>(_ url: URL, as type: T.Type) async throws -> T? {
        var request = URLRequest("GET", url)
        request.timeoutInterval = 20
        let (data, response) = try await http.send(request)
        if response.statusCode == 404 { return nil }
        guard (200..<300).contains(response.statusCode) else {
            throw HTTPError(status: response.statusCode, body: data, url: url)
        }
        return try JSONDecoder().decode(T.self, from: data)
    }
}
