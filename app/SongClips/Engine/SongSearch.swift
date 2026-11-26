import Foundation

/// The search of the Find screen, in Swift: songs from iTunes, audio sources from YouTube, and
/// the names of a pasted YouTube link. It replaces `--search-songs`, `--sources` and
/// `--dry-run --json` of songclip.py, with the same results.
struct SongSearch: Sendable {
    var http: any HTTPClient
    var youtube: any YouTubeClient

    static func app() -> SongSearch {
        SongSearch(http: URLSessionHTTPClient(), youtube: YTDLPClient())
    }

    // MARK: Songs

    /// Songs on iTunes that match the text. One song for each artist, title and album.
    func songs(matching text: String, limit: Int = 10) async throws -> [SearchSong] {
        struct Response: Decodable { var results: [Track] }
        struct Track: Decodable {
            var artistName: String?
            var trackName: String?
            var collectionName: String?
            var releaseDate: String?
            var trackTimeMillis: Double?
            var artworkUrl100: String?
            var trackId: Int64?
            var trackViewUrl: String?
        }
        let url = URL(string: "https://itunes.apple.com/search")!
            .with(["term": text, "entity": "song", "limit": String(min(200, limit * 4))])
        let results = try await http.decoded(Response.self, from: URLRequest("GET", url)).results

        let norm = SourceRanking.norm
        var seen = Set<[String]>()
        var songs: [SearchSong] = []
        for track in results {
            guard let artist = track.artistName, let title = track.trackName else { continue }
            guard seen.insert([norm(artist), norm(title), norm(track.collectionName ?? "")]).inserted else { continue }
            songs.append(SearchSong(
                artist: artist, song: title, album: track.collectionName,
                year: String((track.releaseDate ?? "").prefix(4)),
                seconds: (track.trackTimeMillis ?? 0) / 1000,
                artwork: (track.artworkUrl100 ?? "").replacingOccurrences(of: "100x100bb", with: "600x600bb"),
                trackId: track.trackId, url: track.trackViewUrl))
            if songs.count >= limit { break }
        }
        return songs
    }

    // MARK: Sources

    /// The YouTube videos for the song, best first. The length of the album track helps the
    /// ranking: it comes from the song, or from iTunes when the song has no length.
    func sources(for song: SearchSong) async throws -> SourcesResponse {
        var albumSeconds = song.seconds ?? 0
        if albumSeconds <= 0 {
            let finder = SongLinkFinder(http: http, spotify: nil)
            let query = SongLinkQuery(artist: song.artist, title: song.song, album: song.album, itunesTrackId: song.trackId)
            albumSeconds = await finder.itunesTrack(query)?.seconds ?? 0
        }

        var entries: [VideoEntry] = []
        var seen = Set<String>()
        var failure: (any Error)?
        var anyAnswer = false
        for query in ["\(song.artist) - \(song.song)", "\(song.artist) \(song.song) official audio"] {
            do {
                for entry in try await youtube.search(query, count: 8) {
                    guard let id = entry.id, seen.insert(id).inserted else { continue }
                    entries.append(entry)
                }
                anyAnswer = true
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                failure = error
            }
        }
        // One failed search is not a problem. When both fail, the person must see why.
        if !anyAnswer, let failure { throw failure }

        let sources = SourceRanking.ranked(entries, artist: song.artist, song: song.song, albumSeconds: albumSeconds)
        return SourcesResponse(albumSeconds: albumSeconds, sources: sources)
    }

    // MARK: Links

    /// The video of a pasted YouTube link, with the artist and the song from its title.
    func lookUp(link: String) async throws -> LinkLookupResponse {
        let video = try await youtube.video(link)
        let names = SourceRanking.names(from: video)
        let match = LinkLookupResponse.Match(title: video.title, channel: video.channel,
                                             url: video.webpageURL ?? link, duration: video.duration)
        return LinkLookupResponse(match: match, artist: names.artist, song: names.song,
                                  live: SourceRanking.isLive(video.title ?? ""))
    }
}

// MARK: - YouTube

/// One video from yt-dlp: a search result (`--flat-playlist -J`) or a full video (`-J`).
/// A search result has no `artist`, `track` or `webpage_url`.
struct VideoEntry: Decodable, Sendable, Hashable {
    var id: String?
    var url: String?
    var title: String?
    var channel: String?
    var uploader: String?
    var duration: Double?
    var artist: String?
    var track: String?
    var webpageURL: String?
    /// The still images of the video, in the full video data only.
    var thumbnails: [Thumbnail]?

    struct Thumbnail: Decodable, Sendable, Hashable {
        var url: String
        var width: Double?
        var height: Double?
    }

    enum CodingKeys: String, CodingKey {
        case id, url, title, channel, uploader, duration, artist, track, thumbnails, webpageURL = "webpage_url"
    }

    /// The channel, or the uploader when the channel is missing.
    var channelName: String? { channel.nonEmptyText ?? uploader.nonEmptyText }
}

/// Finds YouTube videos. The app uses yt-dlp. The tests use a fake, so no test runs yt-dlp.
protocol YouTubeClient: Sendable {
    func search(_ query: String, count: Int) async throws -> [VideoEntry]
    func video(_ link: String) async throws -> VideoEntry
}

/// Runs yt-dlp. It does not download a file. It reads the search results or the video data only.
struct YTDLPClient: YouTubeClient {
    static func searchArguments(_ query: String, count: Int) -> [String] {
        ["--flat-playlist", "-J", "--no-warnings", "--", "ytsearch\(count):\(query)"]
    }

    /// `--` stops yt-dlp from reading a link that starts with "-" as an option.
    static func videoArguments(_ link: String) -> [String] {
        ["-J", "--no-warnings", "--no-playlist", "--", link]
    }

    func search(_ query: String, count: Int) async throws -> [VideoEntry] {
        struct Playlist: Decodable { var entries: [VideoEntry?]? }
        let data = try await run(Self.searchArguments(query, count: count))
        return try JSONDecoder().decode(Playlist.self, from: data).entries?.compactMap { $0 } ?? []
    }

    func video(_ link: String) async throws -> VideoEntry {
        try JSONDecoder().decode(VideoEntry.self, from: try await run(Self.videoArguments(link)))
    }

    private func run(_ arguments: [String]) async throws -> Data {
        guard let tool = ProcessRunner.findTool("yt-dlp") else {
            throw EngineError(message: "yt-dlp was not found. Install it with: brew install yt-dlp")
        }
        do {
            return try await ProcessRunner.run(tool, arguments).stdout
        } catch let failure as ProcessFailure {
            throw EngineError(message: failure.lastLine.map(Self.plainError) ?? "yt-dlp stopped with code \(failure.status).")
        }
    }

    /// "ERROR: [youtube] abc: Video unavailable" -> "[youtube] abc: Video unavailable"
    static func plainError(_ line: String) -> String {
        line.hasPrefix("ERROR: ") ? String(line.dropFirst(7)) : line
    }
}

// MARK: - Ranking

/// The ranking and the names of `songclip.py`, in Swift. The tests compare each function with
/// the Python results (SearchParityTests), so change the two together.
enum SourceRanking {
    /// Words that point to a video that is not the studio recording.
    static let badWords = ["live", "cover", "reaction", "remix", "karaoke", "instrumental",
                           "lyrics video", "slowed", "sped up", "8d", "nightcore", "tutorial",
                           "lesson", "piano version", "acoustic version", "full album", "1 hour",
                           "basement", "session", "sessions", "kexp", "tiny desk", "concert",
                           "performance", "festival", "bbc", "unplugged", "demo", "edit",
                           "extended", "bass cover", "drum cover", "guitar cover", "legendado",
                           "letra", "traducida", "sub espanol", "lyrics"]

    /// The words that give a warning badge. Only the first one found shows.
    static let warnWords = ["cover", "remix", "karaoke", "instrumental", "slowed", "sped up", "nightcore", "lyrics"]

    /// Python's `norm`: lower case ASCII letters, digits and single spaces.
    static func norm(_ text: String) -> String { SongLinkFinder.matchKey(text) }

    /// The videos, best first. Videos with the same score keep their order, as Python's sort.
    static func ranked(_ entries: [VideoEntry], artist: String, song: String, albumSeconds: Double) -> [SourceResult] {
        let scored = entries.enumerated().map { (index: $0.offset, entry: $0.element,
                                                 score: score($0.element, artist: artist, song: song, albumSeconds: albumSeconds)) }
        let sorted = scored.sorted { $0.score != $1.score ? $0.score > $1.score : $0.index < $1.index }
        return sorted.enumerated().map { rank, item in
            let entry = item.entry
            return SourceResult(youtubeId: entry.id,
                                url: entry.url.nonEmptyText ?? "https://www.youtube.com/watch?v=\(entry.id ?? "")",
                                title: entry.title, channel: entry.channelName, duration: entry.duration,
                                score: item.score, best: rank == 0,
                                badges: badges(entry, song: song, albumSeconds: albumSeconds))
        }
    }

    static func score(_ entry: VideoEntry, artist: String, song: String, albumSeconds: Double) -> Double {
        let title = norm(entry.title ?? ""), chan = norm(entry.channelName ?? "")
        let a = norm(artist), t = norm(song)
        var score = 0.0
        if !t.isEmpty && title.contains(t) { score += 40 }
        if !a.isEmpty && (title.contains(a) || chan.contains(a)) { score += 25 }
        // YouTube Music makes "Artist - Topic" channels with the studio audio.
        if chan.hasSuffix(" topic") { score += 30 }
        let bareChannel = chan.replacingOccurrences(of: " topic", with: "").replacingOccurrences(of: "vevo", with: "")
        if !a.isEmpty && bareChannel.replacingOccurrences(of: " ", with: "") == a.replacingOccurrences(of: " ", with: "") {
            score += 15
        }
        if !a.isEmpty && chan.contains(a) { score += 10 }
        if chan.contains("vevo") { score += 8 }
        if title.contains("official audio") {
            score += 15
        } else if hasWord(title, "official") {   // not "unofficial"
            score += 6
        }
        for word in badWords where hasWord(title, word) && !t.contains(word) { score -= 35 }
        // A year in the title usually means a live show.
        if hasYear(title) && !hasYear(t) { score -= 10 }
        let duration = entry.duration ?? 0
        if duration != 0 && albumSeconds != 0 {
            // The album length means the timestamps match the record.
            let diff = abs(duration - albumSeconds)
            score += diff <= 3 ? 35 : diff <= 8 ? 15 : diff > 20 ? -20 : 0
        }
        if duration > 15 * 60 {
            score -= 60
        } else if duration != 0 && duration < 60 {
            score -= 40
        }
        return score
    }

    /// Short labels that explain the ranking.
    static func badges(_ entry: VideoEntry, song: String, albumSeconds: Double) -> [SourceResult.Badge] {
        let title = norm(entry.title ?? ""), chan = norm(entry.channelName ?? "")
        let t = norm(song)
        var badges: [SourceResult.Badge] = []
        if chan.hasSuffix(" topic") { badges.append(.init(label: "Topic: studio audio", kind: .good)) }
        if title.contains("official audio") {
            badges.append(.init(label: "Official audio", kind: .good))
        } else if hasWord(title, "official") || chan.contains("vevo") {
            badges.append(.init(label: "Official", kind: .plain))
        }
        if isLive(entry.title ?? "") && !t.contains("live") { badges.append(.init(label: "Live", kind: .warn)) }
        if let word = warnWords.first(where: { hasWord(title, $0) && !t.contains($0) }) {
            badges.append(.init(label: word.prefix(1).uppercased() + word.dropFirst(), kind: .warn))
        }
        let duration = entry.duration ?? 0
        if duration != 0 && albumSeconds != 0 {
            let diff = duration - albumSeconds
            if abs(diff) <= 3 {
                badges.append(.init(label: "Length matches album", kind: .good))
            } else if abs(diff) > 8 {
                // Python's round() rounds a half to the even number.
                let seconds = Int(abs(diff.rounded(.toNearestOrEven)))
                badges.append(.init(label: "\(seconds) s \(diff > 0 ? "longer" : "shorter") than album", kind: .warn))
            }
        }
        return badges
    }

    /// True when the title names a live or session recording.
    static func isLive(_ title: String) -> Bool {
        let live = /\b(live|session|sessions|kexp|tiny desk|concert|unplugged|bbc|performance|festival|basement|acoustic|in studio)\b/
        return title.contains(live.ignoresCase().wordBoundaryKind(.simple))
    }

    /// The best guess of the artist and the song from the video data or its title.
    static func names(from video: VideoEntry) -> (artist: String, song: String) {
        let blank = CharacterSet.whitespacesAndNewlines
        if let artist = video.artist.nonEmptyText, let track = video.track.nonEmptyText {
            let first = artist.split(separator: ",", omittingEmptySubsequences: false).first ?? ""
            return (first.trimmingCharacters(in: blank), track.trimmingCharacters(in: blank))
        }
        var title = video.title ?? ""
        title = title.replacing(/\s*[(\[][^)\]]*[)\]]/, with: "")                  // (Live at …), [HD]
        if let bar = title.firstMatch(of: /\s+[|｜]\s+|\s+\/\/\s+/) {                // "Song | KEXP"
            title = String(title[..<bar.range.lowerBound])
        }
        title = title.replacing(/\s+(live|feat\.?|ft\.?)\b.*$/.ignoresCase().wordBoundaryKind(.simple), with: "")
        title = title.replacingOccurrences(of: "\u{201C}", with: "\"").replacingOccurrences(of: "\u{201D}", with: "\"")
            .trimmingCharacters(in: blank)
        let channel = (video.channelName ?? "").replacing(/\s*-\s*Topic$/, with: "")

        let artist: String, song: String
        if let quoted = title.firstMatch(of: /^(.*?)\s*"([^"]+)"/) {             // Artist "Song" …
            artist = quoted.1.isEmpty ? channel : String(quoted.1)
            song = String(quoted.2)
        } else if let parts = title.firstMatch(of: /^(.+?)(?:\s+[-–—]|:)\s+(.+)$/) {  // Artist - Song, Artist: Song
            artist = String(parts.1)
            song = String(parts.2)
        } else {
            artist = channel
            song = title
        }
        let quotes = CharacterSet(charactersIn: " \"'")
        return (artist.trimmingCharacters(in: quotes), song.trimmingCharacters(in: quotes))
    }

    /// Python's `re.search(rf"\b{word}\b", text)` for a text from `norm`.
    static func hasWord(_ text: String, _ word: String) -> Bool {
        func isWordCharacter(_ c: Character) -> Bool { c.isLetter || c.isNumber || c == "_" }
        var searchRange = text.startIndex..<text.endIndex
        while let found = text.range(of: word, range: searchRange) {
            let before = found.lowerBound == text.startIndex || !isWordCharacter(text[text.index(before: found.lowerBound)])
            let after = found.upperBound == text.endIndex || !isWordCharacter(text[found.upperBound])
            if before && after { return true }
            searchRange = text.index(after: found.lowerBound)..<text.endIndex
        }
        return false
    }

    /// A year from 1900 to 2099 as its own word.
    static func hasYear(_ text: String) -> Bool {
        text.contains(/\b(19|20)\d\d\b/.wordBoundaryKind(.simple))
    }
}

extension Optional where Wrapped == String {
    /// The text, or nil when it is missing or empty. Python's `x or y` treats "" as missing.
    var nonEmptyText: String? {
        switch self {
        case .some(let text) where !text.isEmpty: text
        default: nil
        }
    }
}
