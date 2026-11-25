import Foundation

/// A link or a hashtag in a Bluesky post. Bluesky gives the place as UTF-8 byte offsets.
struct BlueskyFacet: Codable, Equatable, Sendable {
    struct ByteSlice: Codable, Equatable, Sendable {
        var byteStart: Int
        var byteEnd: Int
    }

    struct Feature: Codable, Equatable, Sendable {
        var type: String
        var uri: String?
        var tag: String?

        static func link(_ uri: String) -> Feature { Feature(type: "app.bsky.richtext.facet#link", uri: uri) }
        static func tag(_ tag: String) -> Feature { Feature(type: "app.bsky.richtext.facet#tag", tag: tag) }

        enum CodingKeys: String, CodingKey {
            case type = "$type"
            case uri, tag
        }
    }

    var index: ByteSlice
    var features: [Feature]
}

/// Text with facets, so the links and hashtags in a Bluesky post work.
struct BlueskyText: Equatable, Sendable {
    var text: String
    var facets: [BlueskyFacet]

    /// The text with a facet for each URL and each hashtag in it.
    static func detected(_ text: String) -> BlueskyText {
        var facets: [BlueskyFacet] = []
        let range = NSRange(text.startIndex..., in: text)
        for match in urlPattern.matches(in: text, range: range) {
            guard let slice = byteSlice(match.range, in: text) else { continue }
            facets.append(BlueskyFacet(index: slice, features: [.link((text as NSString).substring(with: match.range))]))
        }
        for match in tagPattern.matches(in: text, range: range) {
            let name = (text as NSString).substring(with: match.range(at: 1))
            // Bluesky does not make a tag from digits only, and a tag has 64 characters or less.
            guard !name.allSatisfy(\.isNumber), name.count <= 64, let slice = byteSlice(match.range, in: text) else { continue }
            facets.append(BlueskyFacet(index: slice, features: [.tag(name)]))
        }
        return BlueskyText(text: text, facets: facets.sorted { $0.index.byteStart < $1.index.byteStart })
    }

    /// The reply with the links post. Each "Label: URL" line becomes one short link, and all the
    /// links go on one line: "Listen: Spotify · Apple Music · YouTube". A line that is only a URL
    /// (song.link) gets the host name as its label. The other lines stay as they are.
    ///
    /// This keeps the reply below the 300 characters of Bluesky, because the URLs do not show.
    static func linksReply(_ linksPost: String) -> BlueskyText {
        var lines: [Line] = []
        var links: [(label: String, url: String)] = []
        for raw in linksPost.components(separatedBy: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if let link = Self.link(in: line) {
                if links.isEmpty { lines.append(.links) }
                links.append(link)
            } else {
                lines.append(.text(line))
            }
        }

        var text = ""
        var facets: [BlueskyFacet] = []
        for (number, line) in lines.enumerated() {
            if number > 0 { text += "\n" }
            switch line {
            case .text(let value):
                let detected = detected(value)
                let offset = text.utf8.count
                facets += detected.facets.map { facet in
                    var facet = facet
                    facet.index.byteStart += offset
                    facet.index.byteEnd += offset
                    return facet
                }
                text += value
            case .links:
                text += "Listen: "
                for (position, link) in links.enumerated() {
                    if position > 0 { text += " · " }
                    let start = text.utf8.count
                    text += link.label
                    facets.append(BlueskyFacet(index: .init(byteStart: start, byteEnd: text.utf8.count),
                                               features: [.link(link.url)]))
                }
            }
        }
        // Blank lines at the end do not show, so they go.
        while text.hasSuffix("\n") { text.removeLast() }
        return BlueskyText(text: text, facets: facets)
    }

    private enum Line {
        case text(String)
        case links
    }

    /// "Spotify: https://…" → ("Spotify", "https://…"). "https://song.link/…" → ("song.link", …).
    private static func link(in line: String) -> (label: String, url: String)? {
        if let match = line.wholeMatch(of: #/(?<label>[^:]+?):\s+(?<url>https?://\S+)/#) {
            return (String(match.label), String(match.url))
        }
        if line.wholeMatch(of: #/https?://\S+/#) != nil, let url = URL(string: line), var host = url.host() {
            if host.hasPrefix("www.") { host.removeFirst(4) }
            return (host, line)
        }
        return nil
    }

    // The same patterns as songpost.py. A URL does not end with punctuation.
    private static let urlPattern = try! NSRegularExpression(pattern: #"https?://[^\s<>"]+[^\s<>".,;:!?)\]]"#)
    private static let tagPattern = try! NSRegularExpression(pattern: #"(?:^|(?<=\s))#([^\s#.,;:!?()\[\]]+)"#)

    private static func byteSlice(_ range: NSRange, in text: String) -> BlueskyFacet.ByteSlice? {
        guard let swiftRange = Range(range, in: text) else { return nil }
        let start = text.utf8.distance(from: text.startIndex, to: swiftRange.lowerBound)
        let end = text.utf8.distance(from: text.startIndex, to: swiftRange.upperBound)
        return .init(byteStart: start, byteEnd: end)
    }
}
