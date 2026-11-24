import Foundation

/// A song match from `songclip.py --search-songs`.
struct SearchSong: Decodable, Sendable, Identifiable, Hashable {
    var artist: String
    var song: String
    var album: String?
    var year: String?
    var seconds: Double?
    var artwork: String?
    var trackId: Int64?
    var url: String?
    /// True when the song came from a pasted YouTube link, not from iTunes.
    var fromLink = false

    enum CodingKeys: String, CodingKey {
        case artist, song, album, year, seconds, artwork, trackId, url
    }

    var id: String { "\(trackId ?? 0)|\(artist)|\(song)|\(album ?? "")" }

    var artworkURL: URL? {
        guard let artwork, !artwork.isEmpty else { return nil }
        return URL(string: artwork)
    }

    /// "Artist · Album · 2007"
    var details: String {
        [artist, album, year].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

/// A ranked YouTube result from `songclip.py --sources`.
struct SourceResult: Decodable, Sendable, Identifiable, Hashable {
    struct Badge: Decodable, Sendable, Hashable {
        enum Kind: String, Decodable, Sendable { case good, warn, plain }
        var label: String
        var kind: Kind
    }

    var youtubeId: String?
    var url: String
    var title: String?
    var channel: String?
    var duration: Double?
    var score: Double?
    var best: Bool
    var badges: [Badge]

    enum CodingKeys: String, CodingKey {
        case youtubeId = "id", url, title, channel, duration, score, best, badges
    }

    var id: String { youtubeId ?? url }
    var displayTitle: String { title ?? url }
    var isLive: Bool { badges.contains { $0.label == "Live" } }
}

struct SongSearchResponse: Decodable, Sendable {
    var songs: [SearchSong]
}

struct SourcesResponse: Decodable, Sendable {
    var albumSeconds: Double?
    var sources: [SourceResult]

    enum CodingKeys: String, CodingKey {
        case albumSeconds = "album_seconds", sources
    }
}

/// The `--dry-run --json` result for a pasted YouTube link.
struct LinkLookupResponse: Decodable, Sendable {
    struct Match: Decodable, Sendable {
        var title: String?
        var channel: String?
        var url: String
        var duration: Double?
    }
    var match: Match
    var artist: String
    var song: String
    var live: Bool

    /// The link as a song plus its only source.
    var asSongAndSource: (SearchSong, SourceResult) {
        let song = SearchSong(artist: artist, song: song, seconds: match.duration, fromLink: true)
        let source = SourceResult(youtubeId: Self.videoID(from: match.url), url: match.url, title: match.title,
                                  channel: match.channel, duration: match.duration, score: nil, best: true,
                                  badges: live ? [.init(label: "Live", kind: .warn)] : [])
        return (song, source)
    }

    static func videoID(from url: String) -> String? {
        guard let comps = URLComponents(string: url) else { return nil }
        if let v = comps.queryItems?.first(where: { $0.name == "v" })?.value { return v }
        let last = comps.path.split(separator: "/").last.map(String.init)
        return (last?.isEmpty ?? true) ? nil : last
    }
}

/// Typed calls to the engine.
enum EngineAPI {
    static func searchSongs(_ text: String) async throws -> [SearchSong] {
        let data = try await PythonEngine.run(["--search-songs=\(text)"])
        return try JSONDecoder().decode(SongSearchResponse.self, from: data).songs
    }

    static func sources(for song: SearchSong) async throws -> [SourceResult] {
        var args = ["--sources"]
        if let album = song.album, !album.isEmpty { args.append("--album=\(album)") }
        if let seconds = song.seconds, seconds > 0 { args.append("--album-seconds=\(seconds)") }
        args += ["--", song.artist, song.song]
        let data = try await PythonEngine.run(args)
        return try JSONDecoder().decode(SourcesResponse.self, from: data).sources
    }

    static func lookUp(link: String) async throws -> LinkLookupResponse {
        let data = try await PythonEngine.run(["--dry-run", "--json", "--", link, "0"])
        return try JSONDecoder().decode(LinkLookupResponse.self, from: data)
    }
}

/// 318.2 -> "5:18"
func formatTime(_ seconds: Double?) -> String {
    guard let seconds, seconds.isFinite, seconds >= 0 else { return "" }
    let s = Int(seconds.rounded())
    return String(format: "%d:%02d", s / 60, s % 60)
}
