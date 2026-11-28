import Foundation

/// A links post split into its text lines and its links. The Bluesky reply and the summary in
/// the share sheet both use it, so the two read the links post the same way.
///
/// Each "Label: URL" line is one link, and a line that is only a URL (song.link) gets the host
/// name as its label. All the links go on one line, in the place of the first link. The other
/// lines stay as they are. Blank lines at the end go.
struct LinksSummary: Equatable, Sendable {
    struct Link: Equatable, Sendable {
        var label: String
        var url: String
    }

    enum Line: Equatable, Sendable {
        case text(String)
        /// The one line with all the links.
        case links
    }

    var lines: [Line]
    var links: [Link]

    /// The names of the services, for example "Spotify", "Apple Music", "YouTube".
    var services: [String] { links.map(\.label) }

    static func make(from linksPost: String) -> LinksSummary {
        var lines: [Line] = []
        var links: [Link] = []
        for raw in linksPost.components(separatedBy: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if let link = link(in: line) {
                if links.isEmpty { lines.append(.links) }
                links.append(link)
            } else {
                lines.append(.text(line))
            }
        }
        while lines.last == .text("") { lines.removeLast() }
        return LinksSummary(lines: lines, links: links)
    }

    /// The summary as plain lines: the text lines, and the links as one line of service names,
    /// "Spotify · Apple Music · YouTube".
    var plainLines: [String] {
        lines.map { line in
            switch line {
            case .text(let value): value
            case .links: services.joined(separator: Self.separator)
            }
        }
    }

    static let separator = " · "

    /// "Spotify: https://…" → ("Spotify", "https://…"). "https://song.link/…" → ("song.link", …).
    static func link(in line: String) -> Link? {
        if let match = line.wholeMatch(of: #/(?<label>[^:]+?):\s+(?<url>https?://\S+)/#) {
            return Link(label: String(match.label), url: String(match.url))
        }
        if line.wholeMatch(of: #/https?://\S+/#) != nil, let url = URL(string: line), var host = url.host() {
            if host.hasPrefix("www.") { host.removeFirst(4) }
            return Link(label: host, url: line)
        }
        return nil
    }
}
