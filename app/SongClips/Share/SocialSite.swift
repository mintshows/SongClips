import Foundation

/// A social site that a clip can go to. The raw value is the `post.platform` value in the library.
enum SocialSite: String, CaseIterable, Identifiable, Codable, Sendable {
    case bluesky, mastodon, threads, x, facebook, instagram, tiktok

    var id: String { rawValue }

    var name: String {
        switch self {
        case .bluesky: "Bluesky"
        case .mastodon: "Mastodon"
        case .threads: "Threads"
        case .x: "X"
        case .facebook: "Facebook"
        case .instagram: "Instagram"
        case .tiktok: "TikTok"
        }
    }

    /// The most characters in one post, as the site counts them (see `count(_:)`).
    var limit: Int {
        switch self {
        case .bluesky: 300
        case .mastodon, .threads: 500
        case .x: 280
        case .facebook: 63_206
        case .instagram: 2_200
        case .tiktok: 4_000
        }
    }

    /// False when the limit is so high that a count does not help.
    var showsCount: Bool { limit < 10_000 }

    /// The sites that are checked the first time.
    static let defaultSelection: [SocialSite] = [.bluesky, .mastodon]

    // MARK: Character counts

    /// The length of the text as the site counts it.
    /// - Bluesky, Threads, Instagram, TikTok, Facebook: one for each character that you see (grapheme).
    /// - Mastodon: a link counts as 23, other text by Unicode code point.
    /// - X: a link counts as 23. Latin and most punctuation count as 1, other characters
    ///   (for example CJK and emoji) count as 2.
    func count(_ text: String) -> Int {
        switch self {
        case .bluesky, .threads, .instagram, .tiktok, .facebook:
            return text.count
        case .mastodon:
            return Self.replacingLinks(in: text).unicodeScalars.count
        case .x:
            return Self.replacingLinks(in: text).reduce(0) { $0 + Self.xWeight(of: $1) }
        }
    }

    /// Text with each link replaced by 23 characters.
    static func replacingLinks(in text: String) -> String {
        text.replacing(#/https?://[^\s]+/#, with: String(repeating: "x", count: 23))
    }

    /// The X weight of one character.
    private static func xWeight(of character: Character) -> Int {
        let scalars = character.unicodeScalars
        if scalars.count > 1, scalars.contains(where: { $0.properties.isEmoji && $0.value > 0xFF }) { return 2 }
        if let first = scalars.first, first.properties.isEmojiPresentation { return 2 }
        return scalars.reduce(0) { total, scalar in
            let v = scalar.value
            let light = v <= 0x10FF || (0x2000...0x200D).contains(v) || (0x2010...0x201F).contains(v)
                || (0x2032...0x2037).contains(v)
            return total + (light ? 1 : 2)
        }
    }

    // MARK: Browser

    /// The page that starts a new post. Where the site allows it, the text is filled in.
    func composeURL(text: String, mastodonServer: String) -> URL? {
        let query = text.addingPercentEncoding(withAllowedCharacters: .urlQueryValueAllowed) ?? ""
        switch self {
        case .bluesky: return URL(string: "https://bsky.app/intent/compose?text=\(query)")
        case .mastodon:
            let server = MastodonServer.normalized(mastodonServer) ?? MastodonServer.fallback
            return URL(string: "https://\(server)/share?text=\(query)")
        case .threads: return URL(string: "https://www.threads.com/intent/post?text=\(query)")
        case .x: return URL(string: "https://x.com/intent/post?text=\(query)")
        case .facebook: return URL(string: "https://www.facebook.com/")
        case .instagram: return URL(string: "https://www.instagram.com/")
        case .tiktok: return URL(string: "https://www.tiktok.com/tiktokstudio/upload")
        }
    }

    /// True when the compose page gets the text. Facebook, Instagram and TikTok need Paste.
    var fillsInText: Bool { ![.facebook, .instagram, .tiktok].contains(self) }
}

/// The Mastodon server (instance) of the user, for example "mastodon.social".
enum MastodonServer {
    static let key = "mastodonServer"
    static let fallback = "mastodon.social"

    /// "https://Mastodon.Social/" → "mastodon.social". Nil when the text is not a host name.
    static func normalized(_ text: String) -> String? {
        var host = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        for prefix in ["https://", "http://"] where host.hasPrefix(prefix) { host.removeFirst(prefix.count) }
        host = String(host.prefix { $0 != "/" })
        if host.hasPrefix("@") { host = String(host.split(separator: "@").last ?? "") }
        guard host.contains("."), host.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "." || $0 == "-" }) else {
            return nil
        }
        return host
    }
}

extension CharacterSet {
    /// The characters that can stay as they are in a URL query value.
    static let urlQueryValueAllowed: CharacterSet = {
        var set = CharacterSet.urlQueryAllowed
        set.remove(charactersIn: "&=+#?")
        return set
    }()
}

/// Hashtag suggestions for the caption.
enum Hashtags {
    static func suggestions(artist: String) -> [String] {
        var tags = ["#NowPlaying"]
        if let artistTag = tag(from: artist) { tags.append(artistTag) }
        tags += ["#SongOfTheDay", "#NewMusic"]
        return tags
    }

    /// "Built to Spill" → "#BuiltToSpill". Nil when no letters or digits are left.
    static func tag(from text: String) -> String? {
        let words = text.split { !($0.isLetter || $0.isNumber) }
        let joined = words.map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined()
        return joined.isEmpty ? nil : "#" + joined
    }

    static func contains(_ tag: String, in caption: String) -> Bool {
        caption.split(whereSeparator: \.isWhitespace).contains { $0.lowercased() == tag.lowercased() }
    }

    /// Adds the tag at the end, or removes it when the caption has it.
    static func toggle(_ tag: String, in caption: String) -> String {
        if contains(tag, in: caption) {
            let pattern = "(^|[ \\t]+)" + NSRegularExpression.escapedPattern(for: tag) + "(?=\\s|$)"
            guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive, .anchorsMatchLines])
            else { return caption }
            let range = NSRange(caption.startIndex..., in: caption)
            let removed = regex.stringByReplacingMatches(in: caption, range: range, withTemplate: "")
            // A tag at the start of a line leaves a space before the next word.
            return removed.components(separatedBy: "\n")
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .joined(separator: "\n")
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let trimmed = caption.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? tag : trimmed + " " + tag
    }
}
