import Foundation

/// A streaming service that can have a line in the links post. The order is the order of the lines.
enum LinkService: String, CaseIterable, Identifiable, Codable, Sendable {
    /// The song.link page that lists every service.
    case songlink
    case spotify, appleMusic, youtubeMusic, youtube, tidal, amazonMusic, deezer, pandora, soundcloud, bandcamp

    var id: String { rawValue }

    var label: String {
        switch self {
        case .songlink: "song.link"
        case .spotify: "Spotify"
        case .appleMusic: "Apple Music"
        case .youtubeMusic: "YouTube Music"
        case .youtube: "YouTube"
        case .tidal: "Tidal"
        case .amazonMusic: "Amazon Music"
        case .deezer: "Deezer"
        case .pandora: "Pandora"
        case .soundcloud: "SoundCloud"
        case .bandcamp: "Bandcamp"
        }
    }

    /// The text before the URL in the post. The song.link line is the bare URL.
    var linePrefix: String {
        switch self {
        case .songlink: ""
        case .amazonMusic: "Amazon Music: "
        default: "\(label): "
        }
    }

    func line(_ url: String) -> String { linePrefix + url }

    /// What the scripts used before this setting existed.
    static let defaultSelection: [LinkService] = [.spotify, .appleMusic, .youtube]
}

/// The streaming links found for a clip. Search links (fallbacks) are not stored: they do not
/// count as a found link, so their checkbox is off.
struct ClipLinks: Equatable, Sendable {
    var urls: [LinkService: String] = [:]

    func url(for service: LinkService) -> String? { urls[service] }

    /// From the engine result: `{"links": {...}, "search_fallbacks": [...], "songlink": "..."}`.
    init(engineLinks: EngineLinks) {
        for (key, url) in engineLinks.links where !engineLinks.searchFallbacks.contains(key) {
            if let service = LinkService(rawValue: key) { urls[service] = url }
        }
        if let page = engineLinks.songlink, !page.isEmpty { urls[.songlink] = page }
    }

    init(urls: [LinkService: String] = [:]) { self.urls = urls }

    /// From a links post: the "Service: url" lines and a bare song.link URL.
    /// Old clips (from the scripts, or made before issue #48) keep their links this way.
    init(parsing text: String) {
        for raw in text.split(separator: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("https://song.link/") || line.hasPrefix("https://album.link/") {
                urls[.songlink] = urls[.songlink] ?? line
                continue
            }
            for service in LinkService.allCases where service != .songlink && line.hasPrefix(service.linePrefix) {
                let url = String(line.dropFirst(service.linePrefix.count)).trimmingCharacters(in: .whitespaces)
                // "Spotify (search): …" lines from the scripts are search links, so they do not count.
                if url.hasPrefix("http") { urls[service] = urls[service] ?? url }
            }
        }
    }

    var json: String? {
        let object = Dictionary(uniqueKeysWithValues: urls.map { ($0.key.rawValue, $0.value) })
        return (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .withoutEscapingSlashes]))
            .flatMap { String(data: $0, encoding: .utf8) }
    }

    init?(json: String?) {
        guard let data = json?.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: String] else { return nil }
        for (key, url) in object {
            if let service = LinkService(rawValue: key) { urls[service] = url }
        }
    }
}

/// The `links` part of the `songclip.py --json` result.
struct EngineLinks: Decodable, Sendable, Equatable {
    var links: [String: String]
    var searchFallbacks: [String]
    var songlink: String?

    enum CodingKeys: String, CodingKey {
        case links, songlink
        case searchFallbacks = "search_fallbacks"
    }

    init(links: [String: String], searchFallbacks: [String] = [], songlink: String? = nil) {
        self.links = links
        self.searchFallbacks = searchFallbacks
        self.songlink = songlink
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        links = try c.decodeIfPresent([String: String].self, forKey: .links) ?? [:]
        searchFallbacks = try c.decodeIfPresent([String].self, forKey: .searchFallbacks) ?? []
        songlink = try c.decodeIfPresent(String.self, forKey: .songlink)
    }
}

/// Builds and edits the links post text. A checkbox adds or removes only the line of its service,
/// so the edits that a person makes to other lines stay.
enum LinksPost {
    /// "🎵 Artist — Song", a blank line, then one line for each selected service that has a link.
    static func make(artist: String, title: String, links: ClipLinks, selected: Set<LinkService>) -> String {
        let lines = LinkService.allCases
            .filter { selected.contains($0) }
            .compactMap { service in links.url(for: service).map(service.line) }
        return (["🎵 \(artist) — \(title)", ""] + lines).joined(separator: "\n")
    }

    /// True when the text has the link of the service.
    static func contains(_ text: String, service: LinkService, links: ClipLinks) -> Bool {
        guard let url = links.url(for: service) else { return false }
        return text.split(separator: "\n").contains { $0.contains(url) }
    }

    /// Adds or removes the line of one service.
    static func set(_ service: LinkService, on: Bool, in text: String, links: ClipLinks) -> String {
        guard let url = links.url(for: service) else { return text }
        var lines = text.components(separatedBy: "\n")
        if !on {
            lines.removeAll { $0.contains(url) }
            return lines.joined(separator: "\n").replacing(/\n+$/, with: "")
        }
        if contains(text, service: service, links: links) { return text }

        // The line goes after the last line of a service that comes earlier, else before the first
        // line of a service that comes later, else at the end after a blank line.
        let order = LinkService.allCases
        let position = order.firstIndex(of: service)!
        func index(of other: LinkService) -> Int? {
            links.url(for: other).flatMap { otherURL in lines.lastIndex { $0.contains(otherURL) } }
        }
        if let after = order[..<position].compactMap(index(of:)).max() {
            lines.insert(service.line(url), at: after + 1)
        } else if let before = order[(position + 1)...].compactMap(index(of:)).min() {
            lines.insert(service.line(url), at: before)
        } else {
            while lines.last?.trimmingCharacters(in: .whitespaces).isEmpty == true { lines.removeLast() }
            if !lines.isEmpty { lines.append("") }
            lines.append(service.line(url))
        }
        return lines.joined(separator: "\n")
    }
}

/// The services checked last. They are the default for the next clip.
enum LinksPostDefaults {
    static let key = "linksPostServices"

    static func selection(in defaults: UserDefaults = .standard) -> Set<LinkService> {
        guard let keys = defaults.stringArray(forKey: key) else { return Set(LinkService.defaultSelection) }
        return Set(keys.compactMap(LinkService.init(rawValue:)))
    }

    static func set(_ service: LinkService, on: Bool, in defaults: UserDefaults = .standard) {
        var selection = selection(in: defaults)
        if on { selection.insert(service) } else { selection.remove(service) }
        defaults.set(LinkService.allCases.filter(selection.contains).map(\.rawValue), forKey: key)
    }
}
