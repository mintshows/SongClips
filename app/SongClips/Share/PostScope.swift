import Foundation

/// What the main button of the Share screen does with the checked sites. The button acts on each
/// checked site that has no post yet: a site with a login gets the clip directly, the other sites
/// open in a browser. A site that can post directly but has no login opens in the browser too.
struct PostScope: Equatable, Sendable {
    /// The checked sites, in the order of the screen.
    var checked: [SocialSite] = []
    /// The checked sites that have the clip already. The button leaves them out.
    var done: [SocialSite] = []
    /// The checked sites that get the clip directly from the app.
    var direct: [SocialSite] = []
    /// The checked sites that open in a browser.
    var browser: [SocialSite] = []
    /// The sites in `direct` and `browser` with a text that is too long.
    var tooLong: [SocialSite] = []
    /// True when a direct post gets a reply with the links.
    var withReply = false

    init(checked: [SocialSite], needsPost: (SocialSite) -> Bool, postsDirectly: (SocialSite) -> Bool,
         isTooLong: (SocialSite) -> Bool = { _ in false }, hasReply: (SocialSite) -> Bool = { _ in false }) {
        self.checked = SocialSite.allCases.filter(checked.contains)
        for site in self.checked {
            guard needsPost(site) else { done.append(site); continue }
            if postsDirectly(site) { direct.append(site) } else { browser.append(site) }
            if isTooLong(site) { tooLong.append(site) }
        }
        withReply = direct.contains(where: hasReply)
    }

    /// The sites that the button acts on, in the order of the screen.
    var sites: [SocialSite] { SocialSite.allCases.filter { direct.contains($0) || browser.contains($0) } }

    /// The sites in `browser` that can post directly after a login in Settings.
    var needsLogin: [SocialSite] { browser.filter(\.supportsDirectPosting) }

    /// False when there is nothing to do, or when the text is too long for a direct post.
    var canRun: Bool { !sites.isEmpty && !direct.contains(where: tooLong.contains) }

    /// True when the button posts to a site, so it asks first.
    var needsConfirmation: Bool { !direct.isEmpty }

    /// The title of the button. It names the site when there is one, else the number of sites.
    /// When no site gets a direct post, the title says that the sites open in the browser.
    var title: String {
        let sites = sites
        switch sites.count {
        case 0: return PostSongClipButton.title
        case 1: return direct.isEmpty ? "Open \(sites[0].name) in Browser" : "Post to \(sites[0].name)"
        default: return direct.isEmpty ? "Open \(sites.count) Sites in Browser" : "Post to \(sites.count) Sites"
        }
    }

    var systemImage: String { direct.isEmpty ? "safari" : "paperplane.fill" }

    /// The text next to the button. It tells what happens to each checked site.
    var summary: String {
        guard !checked.isEmpty else { return "Check the sites to post to." }
        guard !sites.isEmpty else { return "The clip is posted on all checked sites." }
        guard tooLong.isEmpty else { return "The text is too long for \(Self.names(tooLong))." }
        var parts: [String] = []
        if !direct.isEmpty {
            parts.append("Posts to \(Self.names(direct))" + (withReply ? ": the clip, then a reply with the links." : "."))
        }
        let opens = browser.filter { !needsLogin.contains($0) }
        if !opens.isEmpty { parts.append("Opens \(Self.names(opens)).") }
        let login = needsLogin
        if !login.isEmpty {
            parts.append(login.count == 1
                         ? "\(login[0].name) is not logged in, so it opens in your browser."
                         : "\(Self.names(login)) are not logged in, so they open in your browser.")
        }
        if !done.isEmpty { parts.append("The clip is on \(Self.names(done)) already.") }
        return parts.joined(separator: " ")
    }

    static func names(_ sites: [SocialSite]) -> String {
        ListFormatter.localizedString(byJoining: sites.map(\.name))
    }
}

/// The one action that a site row shows next to the site, for the state of the site now.
enum SiteNextStep: Equatable, Sendable {
    /// The site can post directly, but it has no login.
    case logIn
    /// The site opened in a browser. Mark it as posted when the post is out.
    case markPosted
    /// The post is out and has a link.
    case viewPost(URL)
}
