import Foundation

extension SocialSite {
    /// The sites in the Post in Browser screen. Bluesky and Mastodon get direct posting (#14, #15),
    /// so until then they open in the default browser.
    static let builtInBrowserSites: [SocialSite] = [.x, .threads, .instagram, .facebook]

    var usesBuiltInBrowser: Bool { Self.builtInBrowserSites.contains(self) }

    /// True when the logo is the name of the site. The X logo is the letter X, so its tab shows
    /// only the logo. Logo and name together read "X X".
    var logoShowsName: Bool { self == .x }

    /// The page that a new tab opens.
    var homeURL: URL? {
        switch self {
        case .bluesky: URL(string: "https://bsky.app/")
        case .mastodon: URL(string: "https://\(MastodonServer.fallback)/")
        case .threads: URL(string: "https://www.threads.com/")
        case .x: URL(string: "https://x.com/home")
        case .facebook: URL(string: "https://www.facebook.com/")
        case .instagram: URL(string: "https://www.instagram.com/")
        }
    }

    /// True when the address is the page of one post on this site, so Mark as Posted can keep it.
    /// - X: x.com/<name>/status/<id>
    /// - Threads: threads.com/@<name>/post/<id>
    /// - Instagram: instagram.com/p/<id> or /reel/<id>
    /// - Facebook: facebook.com/<name>/posts/<id>, /reel/<id>, /watch?v=, or permalink.php
    /// - Bluesky: bsky.app/profile/<name>/post/<id>
    /// - Mastodon: <server>/@<name>/<number>
    func isPostURL(_ url: URL) -> Bool {
        guard let host = url.host()?.lowercased() else { return false }
        let parts = url.pathComponents.filter { $0 != "/" }
        func isOn(_ names: String...) -> Bool { names.contains { host == $0 || host.hasSuffix("." + $0) } }
        switch self {
        case .x:
            return isOn("x.com", "twitter.com") && parts.count >= 3 && parts[1] == "status"
        case .threads:
            return isOn("threads.com", "threads.net") && parts.count >= 3 && parts[0].hasPrefix("@") && parts[1] == "post"
        case .instagram:
            return isOn("instagram.com") && parts.count >= 2 && ["p", "reel"].contains(parts[parts.count - 2])
        case .facebook:
            guard isOn("facebook.com") else { return false }
            return parts.contains("posts") || parts.first == "reel" || parts.first == "permalink.php"
                || (parts.first == "watch" && url.query()?.contains("v=") == true)
        case .bluesky:
            return isOn("bsky.app") && parts.count == 4 && parts[0] == "profile" && parts[2] == "post"
        case .mastodon:
            return parts.count == 2 && parts[0].hasPrefix("@") && parts[1].allSatisfy(\.isNumber)
        }
    }
}
