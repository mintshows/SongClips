import Foundation

extension SocialSite {
    /// The sites in the Post in Browser screen. Bluesky and Mastodon get direct posting (#14, #15),
    /// so until then they open in the default browser.
    static let builtInBrowserSites: [SocialSite] = [.x, .threads, .instagram, .tiktok, .facebook]

    var usesBuiltInBrowser: Bool { Self.builtInBrowserSites.contains(self) }

    /// The page that a new tab opens.
    var homeURL: URL? {
        switch self {
        case .bluesky: URL(string: "https://bsky.app/")
        case .mastodon: URL(string: "https://\(MastodonServer.fallback)/")
        case .threads: URL(string: "https://www.threads.com/")
        case .x: URL(string: "https://x.com/home")
        case .facebook: URL(string: "https://www.facebook.com/")
        case .instagram: URL(string: "https://www.instagram.com/")
        case .tiktok: URL(string: "https://www.tiktok.com/tiktokstudio/upload")
        }
    }

    /// The domains of the site. A host on one of these domains, or on a subdomain of one, belongs
    /// to the site (#187). Mastodon has many servers, so it has none.
    var domains: [String] {
        switch self {
        case .x: ["x.com", "twitter.com"]
        case .threads: ["threads.com", "threads.net"]
        case .instagram: ["instagram.com"]
        case .tiktok: ["tiktok.com"]
        case .facebook: ["facebook.com"]
        case .bluesky: ["bsky.app"]
        case .mastodon: []
        }
    }

    /// True when the host is on one of the domains of the site, for example "www.x.com" for X.
    func owns(host: String?) -> Bool {
        guard let host = host?.lowercased(), !host.isEmpty else { return false }
        return domains.contains { host == $0 || host.hasSuffix("." + $0) }
    }

    /// Where to click on the site to add a photo or a video to a new post (#168).
    var mediaButtonHint: String {
        switch self {
        case .x: "In the new post, click the photo button under the text."
        case .threads: "In the new thread, click the photo button under the text."
        case .instagram: "Click Create (+) in the sidebar, then click Select From Computer."
        case .tiktok: "Click Select Video, or drag the video into the upload area."
        case .facebook: "In the new post, click Photo/Video."
        case .bluesky: "In the new post, click the image button under the text."
        case .mastodon: "In the new post, click the paper clip button under the text."
        }
    }

    /// True when the address is the page of one post on this site, so Mark as Posted can keep it.
    /// - X: x.com/<name>/status/<id>
    /// - Threads: threads.com/@<name>/post/<id>
    /// - Instagram: instagram.com/p/<id> or /reel/<id>
    /// - TikTok: tiktok.com/@<name>/video/<id>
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
        case .tiktok:
            return isOn("tiktok.com") && parts.count == 3 && parts[0].hasPrefix("@") && parts[1] == "video"
                && parts[2].allSatisfy(\.isNumber)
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
