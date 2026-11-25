import Foundation

/// The state of the posts of one clip on one site, from its records in the library (issue #17).
enum SitePostStatus: Equatable, Sendable {
    /// The app posted the clip (and the reply, when there is one).
    case posted(Date?)
    /// The person posted in a browser and marked the clip as posted.
    case marked(Date?)
    /// The clip post is on the site, but the reply with the links is not.
    case replyFailed(String?)
    /// The clip post did not go out.
    case failed(String?)
    /// The app stopped before the site answered, so the result is not known.
    case notFinished

    var needsAttention: Bool {
        switch self {
        case .posted, .marked: false
        case .replyFailed, .failed, .notFinished: true
        }
    }

    var isOnline: Bool {
        switch self {
        case .posted, .marked, .replyFailed: true
        case .failed, .notFinished: false
        }
    }
}

extension ClipSummary {
    /// The sites with a post record, in the order of the Share screen.
    var postedSites: [SocialSite] {
        let platforms = Set(posts.map(\.platform))
        return SocialSite.allCases.filter { platforms.contains($0.rawValue) }
    }

    func postStatus(on site: SocialSite) -> SitePostStatus? {
        let parts = posts(on: site)
        guard let first = parts.first else { return nil }
        switch first.status {
        case .marked: return .marked(first.postedAt)
        case .failed: return .failed(first.error)
        case .pending: return .notFinished
        case .posted:
            if let reply = parts.dropFirst().first(where: { $0.status == .failed || $0.status == .pending }) {
                return .replyFailed(reply.error ?? "The app stopped before the reply went out.")
            }
            return .posted(first.postedAt)
        }
    }

    /// The sites with a failed or unfinished post.
    var sitesNeedingAttention: [SocialSite] {
        postedSites.filter { postStatus(on: $0)?.needsAttention == true }
    }

    /// True when the clip post on the site went out. A new try then sends only the reply.
    func isClipPosted(on site: SocialSite) -> Bool {
        posts(on: site).first?.status == .posted
    }

    /// True when the app posted to the site, so the app can delete the posts there.
    func hasDirectPost(on site: SocialSite) -> Bool {
        posts(on: site).contains { $0.status == .posted && RemotePost($0) != nil }
    }

    /// The address of the clip post on the site.
    func postURL(on site: SocialSite) -> URL? {
        posts(on: site).lazy.compactMap { $0.url.flatMap(URL.init(string:)) }.first
    }
}
