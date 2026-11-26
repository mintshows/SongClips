import Foundation

// Streaming links for a song (issue #18), ported from songlinks.py.
//
// The song.link API is retired, but song.link pages still work. Each source finds only some
// services, so the finder merges several sources that need no key:
//
//   iTunes            -> Apple Music, and the song.link/i/<id> page
//   Deezer            -> Deezer, and the ISRC (the code of the recording)
//   MusicBrainz       -> Spotify (and sometimes Tidal, SoundCloud, Bandcamp), from the ISRC
//   song.link pages   -> Tidal, Amazon Music, Pandora, ...
//   Bandcamp search   -> Bandcamp, from the page of the artist only
//   The clip source   -> YouTube and YouTube Music
//
// With a Spotify app in Settings, the Spotify Web API gives an exact Spotify link too.

/// The links that the finder found for one song.
struct SongLinks: Equatable, Sendable {
    /// The link of each service. A search link is a fallback, see `searchFallbacks`.
    var urls: [LinkService: String] = [:]
    /// The services with a search link only, because no song link was found.
    var searchFallbacks: [LinkService] = []
    /// The best song.link page: the Spotify page lists the most services, else the Apple page.
    var songlink: String?
    var isrc: String?

    /// In the form of the `links` part of the `songclip.py --json` result.
    var engineLinks: EngineLinks {
        let links = Dictionary(uniqueKeysWithValues: urls.filter { $0.key != .songlink }.map { ($0.key.rawValue, $0.value) })
        return EngineLinks(links: links, searchFallbacks: searchFallbacks.map(\.rawValue), songlink: songlink)
    }

    var clipLinks: ClipLinks { ClipLinks(engineLinks: engineLinks) }
}

/// What the finder needs to know about the song. Every value except the names is optional.
struct SongLinkQuery: Sendable {
    var artist: String
    var title: String
    var album: String?
    var itunesTrackId: Int64?
    var durationSeconds: Double?
    /// The YouTube video of the clip.
    var youtubeURL: String?

    init(artist: String, title: String, album: String? = nil, itunesTrackId: Int64? = nil,
         durationSeconds: Double? = nil, youtubeURL: String? = nil) {
        self.artist = artist
        self.title = title
        self.album = album
        self.itunesTrackId = itunesTrackId
        self.durationSeconds = durationSeconds
        self.youtubeURL = youtubeURL
    }

    init(song: Song, source: Source?) {
        self.init(artist: song.artist, title: song.title, album: song.album, itunesTrackId: song.itunesTrackId,
                  durationSeconds: song.durationSeconds, youtubeURL: source?.url)
    }
}

/// A Spotify app (from developer.spotify.com) for the Spotify Web API.
struct SpotifyCredentials: Sendable, Equatable {
    var clientId: String
    var clientSecret: String
}

/// Finds the streaming links of a song. A source that fails is left out: the finder never throws,
/// except when its task is cancelled.
struct SongLinkFinder: Sendable {
    var http: any HTTPClient
    var spotify: SpotifyCredentials?
    /// The pause between requests to MusicBrainz, which asks for one request each second.
    var pause: @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    /// Receives a short note when a source fails.
    var log: @Sendable (String) -> Void = { _ in }

    /// The finder of the app, with the Spotify app from Settings when there is one.
    static func app(log: @escaping @Sendable (String) -> Void = { _ in }) -> SongLinkFinder {
        SongLinkFinder(http: URLSessionHTTPClient(), spotify: SpotifySettings.credentials(), log: log)
    }

    /// A user agent like a browser, for song.link and Bandcamp pages. It has no personal data.
    static let browserAgent = "Mozilla/5.0 (Macintosh) SongClips/1.0"

    func find(_ query: SongLinkQuery) async throws -> SongLinks {
        var found = SongLinks()
        var pages: [String: String] = [:]
        func add(_ service: LinkService, _ url: String) {
            if found.urls[service] == nil { found.urls[service] = url }
        }

        let itunes = await itunesTrack(query)
        try Task.checkCancellation()
        let seconds = itunes?.seconds ?? query.durationSeconds ?? 0
        let album = query.album ?? itunes?.collectionName

        if let itunes, let trackId = itunes.trackId {
            if let view = itunes.trackViewUrl { found.urls[.appleMusic] = Self.cleanURL(view) }
            let (page, links) = await songlinkPage("https://song.link/i/\(trackId)")
            if let page { pages["apple"] = page }
            for (service, url) in links { add(service, url) }
        }

        let deezer = await deezerTrack(query, seconds: seconds, album: album)
        try Task.checkCancellation()
        if let link = deezer?.link { add(.deezer, link) }
        found.isrc = deezer?.isrc
        if let isrc = found.isrc {
            try await pause(.seconds(1))
            for (service, url) in await musicBrainz(isrc: isrc) { add(service, url) }
        }

        if found.urls[.spotify] == nil, let url = await spotifyAPI(isrc: found.isrc, query: query) {
            found.urls[.spotify] = url
        }
        if let spotify = found.urls[.spotify], let id = Self.lastPathPart(spotify) {
            found.urls[.spotify] = "https://open.spotify.com/track/\(id)"
            let (page, links) = await songlinkPage("https://song.link/s/\(id)")
            if let page { pages["spotify"] = page }
            for (service, url) in links { add(service, url) }
        }
        try Task.checkCancellation()

        if found.urls[.bandcamp] == nil,
           let url = await bandcamp(artist: itunes?.artistName ?? query.artist, title: itunes?.trackName ?? query.title, album: album) {
            found.urls[.bandcamp] = url
        }

        if let youtube = query.youtubeURL, let id = LinkLookupResponse.videoID(from: youtube) {
            add(.youtube, "https://www.youtube.com/watch?v=\(id)")
            add(.youtubeMusic, "https://music.youtube.com/watch?v=\(id)")
        }

        // Search links for the main services without a song link.
        let words = Self.pathEscaped("\(query.artist) \(query.title)")
        let fallbacks: [(LinkService, String)] = [
            (.spotify, "https://open.spotify.com/search/\(words)"),
            (.appleMusic, "https://music.apple.com/us/search?term=\(words)"),
            (.youtubeMusic, "https://music.youtube.com/search?q=\(words)"),
        ]
        for (service, url) in fallbacks where found.urls[service] == nil {
            found.urls[service] = url
            found.searchFallbacks.append(service)
        }

        found.songlink = pages["spotify"] ?? pages["apple"]
        return found
    }

    // MARK: iTunes

    struct ITunesTrack: Sendable, Equatable {
        var trackId: Int64?
        var trackViewUrl: String?
        var artistName: String?
        var trackName: String?
        var collectionName: String?
        var seconds: Double?
        /// The 100 × 100 cover. "100x100bb" in the URL can become a larger size.
        var artworkUrl100: String?

        init(_ json: [String: Any]) {
            trackId = (json["trackId"] as? NSNumber)?.int64Value
            trackViewUrl = json["trackViewUrl"] as? String
            artistName = json["artistName"] as? String
            trackName = json["trackName"] as? String
            collectionName = json["collectionName"] as? String
            seconds = (json["trackTimeMillis"] as? NSNumber).map { $0.doubleValue / 1000 }
            artworkUrl100 = json["artworkUrl100"] as? String
        }
    }

    /// The iTunes track: by its ID when the song has one, else the best search result.
    func itunesTrack(_ query: SongLinkQuery) async -> ITunesTrack? {
        if let id = query.itunesTrackId {
            let url = URL(string: "https://itunes.apple.com/lookup")!.with(["id": String(id), "entity": "song"])
            if let results = await json(url, source: "iTunes")?["results"] as? [[String: Any]],
               let track = results.first(where: { $0["wrapperType"] as? String == "track" }) {
                return ITunesTrack(track)
            }
        }
        return await itunesSearch(query)
    }

    /// The search of `itunes_artwork` in songclip.py: the same terms and the same ranking.
    private func itunesSearch(_ query: SongLinkQuery) async -> ITunesTrack? {
        let album = query.album.flatMap { $0.isEmpty ? nil : $0 }
        let a = Self.norm(query.artist), t = Self.norm(query.title)
        var terms = ["\(query.artist) \(query.title)"]
        if let album { terms += ["\(query.artist) \(album)", "\(query.title) \(album)"] }
        var results: [[String: Any]] = []
        for term in terms {
            let url = URL(string: "https://itunes.apple.com/search")!.with(["term": term, "entity": "song", "limit": "50"])
            results += await json(url, source: "iTunes")?["results"] as? [[String: Any]] ?? []
            let albumFound = results.contains {
                Self.albumMatch(album, $0["collectionName"] as? String) && Self.has(Self.norm($0["trackName"] as? String ?? ""), t)
            }
            if album == nil || albumFound { break }
        }
        func rank(_ r: [String: Any]) -> Int {
            let artist = Self.norm(r["artistName"] as? String ?? ""), track = Self.norm(r["trackName"] as? String ?? "")
            var score = 0
            if artist == a { score += 2 } else if Self.has(artist, a) { score += 1 }
            if track == t { score += 2 } else if Self.has(track, t) { score += 1 }
            if Self.albumMatch(album, r["collectionName"] as? String) { score += 5 }
            return score
        }
        let good = results.filter { rank($0) >= 2 && Self.has(Self.norm($0["trackName"] as? String ?? ""), t) }
        // The first result with the highest rank, as Python's max().
        var best: [String: Any]?
        for result in good where best == nil || rank(result) > rank(best!) { best = result }
        return best.map(ITunesTrack.init)
    }

    // MARK: Deezer

    struct DeezerTrack: Sendable, Equatable {
        var link: String?
        var isrc: String?
    }

    func deezerTrack(_ query: SongLinkQuery, seconds: Double, album: String?) async -> DeezerTrack? {
        let search = URL(string: "https://api.deezer.com/search")!
        var data = await json(search.with(["q": "artist:\"\(query.artist)\" track:\"\(query.title)\""]), source: "Deezer")?["data"]
            as? [[String: Any]] ?? []
        if data.isEmpty {
            data = await json(search.with(["q": "\(query.artist) \(query.title)"]), source: "Deezer")?["data"] as? [[String: Any]] ?? []
        }
        let a = Self.norm(query.artist), t = Self.norm(query.title)
        var candidates = data.filter {
            Self.has(Self.norm(($0["artist"] as? [String: Any])?["name"] as? String ?? ""), a)
                && Self.has(Self.norm($0["title"] as? String ?? ""), t)
        }
        func key(_ d: [String: Any]) -> (Int, Double) {
            let otherAlbum = Self.albumMatch(album, (d["album"] as? [String: Any])?["title"] as? String) ? 0 : 1
            let duration = (d["duration"] as? NSNumber)?.doubleValue ?? 0
            return (otherAlbum, seconds > 0 ? abs(duration - seconds) : 0)
        }
        candidates = candidates.enumerated()
            .sorted { key($0.element) != key($1.element) ? key($0.element) < key($1.element) : $0.offset < $1.offset }
            .map(\.element)
        guard let first = candidates.first else { return nil }
        // The track itself has the ISRC. The search result does not.
        let id = (first["id"] as? NSNumber)?.stringValue ?? ""
        let track = await json(URL(string: "https://api.deezer.com/track/\(id)")!, source: "Deezer") ?? first
        return DeezerTrack(link: track["link"] as? String ?? first["link"] as? String, isrc: track["isrc"] as? String)
    }

    // MARK: MusicBrainz

    func musicBrainz(isrc: String) async -> [(LinkService, String)] {
        let url = URL(string: "https://musicbrainz.org/ws/2/isrc/\(isrc)")!.with(["inc": "url-rels", "fmt": "json"])
        var reply: [String: Any]?
        // MusicBrainz answers 503 when there are too many requests.
        for attempt in 0..<4 {
            do {
                let (data, _) = try await http.checked(URLRequest("GET", url, headers: ["Accept": "application/json"]))
                reply = try JSONSerialization.jsonObject(with: data) as? [String: Any]
                break
            } catch let error as HTTPError {
                if error.status == 404 { return [] }
                try? await pause(.milliseconds(1500 * (attempt + 1)))
            } catch {
                log("MusicBrainz failed: \(error.localizedDescription)")
                return []
            }
        }
        guard let reply else {
            log("MusicBrainz is busy. The app did not get its links.")
            return []
        }
        var out: [(LinkService, String)] = []
        func add(_ service: LinkService, _ url: String) {
            if !out.contains(where: { $0.0 == service }) { out.append((service, url)) }
        }
        for recording in reply["recordings"] as? [[String: Any]] ?? [] {
            for relation in recording["relations"] as? [[String: Any]] ?? [] {
                let u = (relation["url"] as? [String: Any])?["resource"] as? String ?? ""
                if u.contains("open.spotify.com/track/") { add(.spotify, u) }
                else if u.contains("tidal.com") && u.contains("/track/") { add(.tidal, u) }
                else if u.contains("soundcloud.com/") { add(.soundcloud, u) }
                else if u.contains("bandcamp.com/track/") { add(.bandcamp, u) }
                else if u.contains("music.apple.com") { add(.appleMusic, u) }
            }
        }
        return out
    }

    // MARK: Spotify

    /// The exact Spotify track from the Web API, when Settings has a Spotify app.
    func spotifyAPI(isrc: String?, query: SongLinkQuery) async -> String? {
        guard let spotify else { return nil }
        do {
            let basic = Data("\(spotify.clientId):\(spotify.clientSecret)".utf8).base64EncodedString()
            let tokenRequest = URLRequest("POST", URL(string: "https://accounts.spotify.com/api/token")!,
                                          headers: ["Authorization": "Basic \(basic)",
                                                    "Content-Type": "application/x-www-form-urlencoded"],
                                          body: Data("grant_type=client_credentials".utf8))
            struct Token: Decodable { var access_token: String }
            let token = try await http.decoded(Token.self, from: tokenRequest).access_token
            let searches = (isrc.map { ["isrc:\($0)"] } ?? []) + ["track:\"\(query.title)\" artist:\"\(query.artist)\""]
            for search in searches {
                let url = URL(string: "https://api.spotify.com/v1/search")!
                    .with(["q": search, "type": "track", "limit": "5", "market": "US"])
                let (data, _) = try await http.checked(URLRequest("GET", url, headers: ["Authorization": "Bearer \(token)"]))
                let reply = try JSONSerialization.jsonObject(with: data) as? [String: Any]
                let items = (reply?["tracks"] as? [String: Any])?["items"] as? [[String: Any]] ?? []
                if let link = (items.first?["external_urls"] as? [String: Any])?["spotify"] as? String { return link }
            }
        } catch {
            log("Spotify failed: \(error.localizedDescription)")
        }
        return nil
    }

    // MARK: song.link

    /// Reads a song.link page. Returns its address and the link of each service on it.
    func songlinkPage(_ address: String) async -> (page: String?, links: [(LinkService, String)]) {
        guard let url = URL(string: address) else { return (nil, []) }
        let html: String
        do {
            let (data, _) = try await http.checked(URLRequest("GET", url, headers: ["User-Agent": Self.browserAgent]))
            html = String(decoding: data, as: UTF8.self)
        } catch {
            log("song.link failed: \(error.localizedDescription)")
            return (nil, [])
        }
        return Self.parseSonglinkPage(html)
    }

    /// The page data is JSON in the `__NEXT_DATA__` script of the page.
    static func parseSonglinkPage(_ html: String) -> (page: String?, links: [(LinkService, String)]) {
        guard let match = html.firstMatch(of: /<script id="__NEXT_DATA__"[^>]*>(.*?)<\/script>/.dotMatchesNewlines()),
              let object = try? JSONSerialization.jsonObject(with: Data(match.1.utf8)) as? [String: Any],
              let pageData = ((object["props"] as? [String: Any])?["pageProps"] as? [String: Any])?["pageData"] as? [String: Any]
        else { return (nil, []) }
        var links: [(LinkService, String)] = []
        for section in pageData["sections"] as? [[String: Any]] ?? [] {
            for link in section["links"] as? [[String: Any]] ?? [] {
                guard let url = link["url"] as? String, !url.isEmpty,
                      let service = (link["platform"] as? String).flatMap(LinkService.init(rawValue:)), service != .songlink,
                      !links.contains(where: { $0.0 == service }) else { continue }
                links.append((service, cleanURL(url)))
            }
        }
        return (pageData["pageUrl"] as? String, links)
    }

    // MARK: Bandcamp

    /// A Bandcamp track from the page of the artist, or nil. Many uploads use the name of the
    /// artist for covers and bootlegs, so the result must match the artist and the exact title,
    /// and come from the subdomain of the artist or from the same album as iTunes.
    func bandcamp(artist: String, title: String, album: String?) async -> String? {
        let body: [String: Any] = ["search_text": "\(artist) \(title)", "search_filter": "t",
                                   "full_page": false, "fan_id": NSNull()]
        let results: [[String: Any]]
        do {
            let request = URLRequest("POST", URL(string: "https://bandcamp.com/api/bcsearch_public_api/1/autocomplete_elastic")!,
                                     headers: ["User-Agent": Self.browserAgent, "Content-Type": "application/json"],
                                     body: try JSONSerialization.data(withJSONObject: body, options: .sortedKeys))
            let (data, _) = try await http.checked(request)
            let reply = try JSONSerialization.jsonObject(with: data) as? [String: Any]
            results = (reply?["auto"] as? [String: Any])?["results"] as? [[String: Any]] ?? []
        } catch {
            log("Bandcamp failed: \(error.localizedDescription)")
            return nil
        }
        let wantArtist = Self.matchKey(artist)
        let titles: Set = [Self.matchKey(title), Self.matchKey(title, dropBrackets: true)]
        let albums = Set([Self.matchKey(album ?? ""), Self.matchKey(album ?? "", dropBrackets: true)]).subtracting([""])
        for item in results {
            let url = (item["item_url_path"] as? String ?? "").split(separator: "?", omittingEmptySubsequences: false).first.map(String.init) ?? ""
            guard item["type"] as? String == "t", !url.isEmpty,
                  Self.matchKey(item["band_name"] as? String ?? "") == wantArtist,
                  titles.contains(Self.matchKey(item["name"] as? String ?? "")) else { continue }
            let subdomain = URL(string: url)?.host()?.split(separator: ".").first.map(String.init) ?? ""
            if subdomain == wantArtist.replacingOccurrences(of: " ", with: "")
                || albums.contains(Self.matchKey(item["album_name"] as? String ?? "")) {
                return url
            }
        }
        return nil
    }

    // MARK: Helpers

    private func json(_ url: URL, source: String) async -> [String: Any]? {
        do {
            let (data, _) = try await http.checked(URLRequest("GET", url))
            return try JSONSerialization.jsonObject(with: data) as? [String: Any]
        } catch {
            log("\(source) failed: \(error.localizedDescription)")
            return nil
        }
    }

    /// Lower case ASCII letters, digits and spaces: "Beyoncé & Jay-Z" -> "beyonce   jay z".
    static func norm(_ text: String) -> String {
        ascii(text).lowercased().replacing(/[^a-z0-9 ]+/, with: " ").trimmingCharacters(in: .whitespaces)
    }

    /// "Weird Fishes/ Arpeggi" -> "weird fishes arpeggi". With `dropBrackets`, "(Remastered)" goes too.
    static func matchKey(_ text: String, dropBrackets: Bool = false) -> String {
        var text = text
        if dropBrackets { text = text.replacing(/\s*[(\[].*?[)\]]/, with: "") }
        return ascii(text).lowercased()
            .replacing(/[^a-z0-9 ]+/, with: " ")
            .replacing(/\s+/, with: " ")
            .trimmingCharacters(in: .whitespaces)
    }

    /// True when one album name has the other in it. "(Deluxe)" and a first "The" do not count.
    static func albumMatch(_ want: String?, _ got: String?) -> Bool {
        func strip(_ text: String?) -> String {
            let noBrackets = (text ?? "").replacing(/[(\[].*?[)\]]/, with: "")
            return norm(noBrackets).replacing(/\s+/, with: " ").replacing(#/^(a|an|the) /#, with: "")
        }
        guard let want, !want.isEmpty else { return false }
        let w = strip(want), g = strip(got)
        return !w.isEmpty && (has(g, w) || has(w, g))
    }

    /// Python's `part in text`: an empty part is in every text.
    static func has(_ text: String, _ part: String) -> Bool { part.isEmpty || text.contains(part) }

    private static func ascii(_ text: String) -> String {
        String(String.UnicodeScalarView(text.decomposedStringWithCompatibilityMapping.unicodeScalars.filter(\.isASCII)))
    }

    /// Removes the tracking items that song.link adds. Keeps "i", "trackAsin" and "v".
    static func cleanURL(_ url: String) -> String {
        guard var parts = URLComponents(string: url) else { return url }
        let kept = (parts.queryItems ?? []).filter { ["i", "trackAsin", "v"].contains($0.name) }
        parts.queryItems = kept.isEmpty ? nil : kept
        parts.fragment = nil
        if parts.host == "geo.music.apple.com" { parts.host = "music.apple.com" }
        return parts.string ?? url
    }

    /// "https://open.spotify.com/track/abc?si=x" -> "abc"
    static func lastPathPart(_ url: String) -> String? {
        let trimmed = url.hasSuffix("/") ? String(url.dropLast()) : url
        let last = trimmed.split(separator: "/").last.map { String($0.split(separator: "?").first ?? "") }
        return last.flatMap { $0.isEmpty ? nil : $0 }
    }

    /// Percent escapes as Python's urllib.parse.quote: letters, digits, "-._~" and "/" stay.
    static func pathEscaped(_ text: String) -> String {
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~/")
        return text.addingPercentEncoding(withAllowedCharacters: allowed) ?? text
    }
}

/// The optional Spotify app in Settings: the client ID in UserDefaults, the secret in the Keychain.
enum SpotifySettings {
    static let clientIdKey = "spotifyClientId"
    static let secretAccount = "spotify.clientSecret"

    static func credentials(defaults: UserDefaults = .standard, secrets: any SecretStore = KeychainStore.app) -> SpotifyCredentials? {
        guard let id = defaults.string(forKey: clientIdKey), !id.isEmpty,
              let secret = try? secrets.secret(for: secretAccount), !secret.isEmpty else { return nil }
        return SpotifyCredentials(clientId: id, clientSecret: secret)
    }

    static func save(_ credentials: SpotifyCredentials, defaults: UserDefaults = .standard,
                     secrets: any SecretStore = KeychainStore.app) throws {
        try secrets.setSecret(credentials.clientSecret, for: secretAccount)
        defaults.set(credentials.clientId, forKey: clientIdKey)
    }

    static func remove(defaults: UserDefaults = .standard, secrets: any SecretStore = KeychainStore.app) throws {
        try secrets.deleteSecret(for: secretAccount)
        defaults.removeObject(forKey: clientIdKey)
    }
}
