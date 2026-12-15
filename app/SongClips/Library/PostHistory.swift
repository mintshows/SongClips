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
        posts(on: site).lazy.compactMap(\.webURL).first
    }
}

/// The next step for a post that needs attention in the Library: the reason in one line and one
/// button. The cause of the failure chooses both, so the message and the button agree.
struct PostRecovery: Equatable, Sendable {
    enum Action: Equatable, Sendable {
        /// The site has no direct posting. The Share screen opens, to post in a browser.
        case postInBrowser
        /// Settings opens, to log in to the site. After the login, the post can go out again.
        case logInToRetry
        /// The library has no caption for the post. The Share screen opens.
        case openShare
        /// The app posts the clip again.
        case retry
        /// The clip post is on the site. The app sends only the reply again.
        case retryReply

        var title: String {
            switch self {
            case .postInBrowser: "Post Again…"
            case .logInToRetry: "Log In to Retry…"
            case .openShare: "Retry…"
            case .retry: "Retry"
            case .retryReply: "Post the Reply Again"
            }
        }
    }

    /// What went wrong. A missing or refused login replaces the error of the site, so the text
    /// agrees with the button.
    var reason: String
    /// The one button for the next step.
    var action: Action
    /// The retry for the More menu when the button is a login that the site refused. The record
    /// keeps the old error after a new login, so the button stays; the menu then has the retry.
    var retryAfterLogin: Action?

    /// Chooses the step from the failure and the login state. `isLoggedIn` is true when the app
    /// has an account for the site. `needsShareScreen` is true when the library has no caption.
    static func choose(site: SocialSite, status: SitePostStatus, isLoggedIn: Bool,
                       needsShareScreen: Bool) -> PostRecovery {
        guard site.supportsDirectPosting else {
            return PostRecovery(reason: reason(for: status, on: site), action: .postInBrowser)
        }
        guard isLoggedIn else {
            return PostRecovery(reason: reason(for: status, on: site, login: "Not logged in to \(site.name)."),
                                action: .logInToRetry)
        }
        var retry = Action.retry
        if needsShareScreen {
            retry = .openShare
        } else if case .replyFailed = status {
            retry = .retryReply
        }
        if let error = status.error, isLoginError(error, site: site) {
            return PostRecovery(reason: reason(for: status, on: site, login: "\(site.name) did not accept the login."),
                                action: .logInToRetry, retryAfterLogin: retry)
        }
        return PostRecovery(reason: reason(for: status, on: site), action: retry)
    }

    /// The reason line. `login` is the login problem, when there is one: it replaces the error of
    /// the site. A post that did not finish keeps its warning to look on the site first.
    static func reason(for status: SitePostStatus, on site: SocialSite, login: String? = nil) -> String {
        switch status {
        case .failed(let error): login ?? error ?? "The post did not go out."
        case .replyFailed(let error): login ?? error ?? "The reply with the links did not go out."
        case .notFinished: SitePostStatus.notFinishedHelp(site) + (login.map { " " + $0 } ?? "")
        case .posted, .marked: login ?? ""
        }
    }

    /// A short reason to show after "Failed" in a row, for a login problem. `isLoggedIn` is true
    /// when the app has an account for the site. Nil for other failures: the error of the site
    /// can be long, so it stays in the help of the status.
    static func shortReason(for status: SitePostStatus, on site: SocialSite, isLoggedIn: Bool) -> String? {
        switch status {
        case .failed, .replyFailed:
            guard site.supportsDirectPosting else { return nil }
            if !isLoggedIn { return "Not logged in" }
            if let error = status.error, isLoginError(error, site: site) { return "Login not accepted" }
            return nil
        case .posted, .marked, .notFinished:
            return nil
        }
    }

    /// True when the error says that the login is missing or not valid now, for example an
    /// expired token. Other errors, such as a server or network error, are false.
    static func isLoginError(_ error: String, site: SocialSite) -> Bool {
        error == NotLoggedIn(site: site).errorDescription
            || error.range(of: #"HTTP 401\b"#, options: .regularExpression) != nil
    }
}

extension SitePostStatus {
    /// The help text of a post that did not finish.
    static func notFinishedHelp(_ site: SocialSite) -> String {
        "The app stopped before \(site.name) answered. Look on \(site.name) before you post again, so the clip does not go out two times."
    }

    /// The error that the library keeps for the failure.
    var error: String? {
        switch self {
        case .replyFailed(let error), .failed(let error): error
        case .posted, .marked, .notFinished: nil
        }
    }
}
