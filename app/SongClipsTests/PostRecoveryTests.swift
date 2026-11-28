import Foundation
import Testing
@testable import SongClips

/// The next step for a failed post in the Library: the message and the button agree.
/// The tests use only text and states. No test sends a request.
@Suite("Post recovery")
struct PostRecoveryTests {
    private static let serverError = "The server did not answer. Try again later."
    private static let expiredToken = HTTPError(
        status: 401, body: Data(#"{"error":"The access token is invalid"}"#.utf8),
        url: URL(string: "https://mastodon.example/api/v2/media")).errorDescription!

    private func choose(_ status: SitePostStatus, on site: SocialSite = .mastodon,
                        loggedIn: Bool = true, needsShareScreen: Bool = false) -> PostRecovery {
        PostRecovery.choose(site: site, status: status, isLoggedIn: loggedIn, needsShareScreen: needsShareScreen)
    }

    @Test func aServerErrorRetries() {
        let recovery = choose(.failed(Self.serverError))
        #expect(recovery == PostRecovery(reason: Self.serverError, action: .retry, retryAfterLogin: nil))
        #expect(recovery.action.title == "Retry")
    }

    @Test func aNetworkErrorRetries() {
        #expect(choose(.failed(URLError(.timedOut).localizedDescription)).action == .retry)
        #expect(choose(.failed(URLError(.notConnectedToInternet).localizedDescription)).action == .retry)
        #expect(choose(.failed(nil)) == PostRecovery(reason: "The post did not go out.", action: .retry))
    }

    @Test func aMissingLoginLogsInToRetry() {
        // The error says the server. The cause now is the missing login, so the line says that.
        let recovery = choose(.failed(Self.serverError), loggedIn: false)
        #expect(recovery == PostRecovery(reason: "Not logged in to Mastodon.", action: .logInToRetry, retryAfterLogin: nil))
        #expect(recovery.action.title == "Log In to Retry…")
    }

    @Test func anExpiredLoginLogsInToRetry() {
        // One button. The retry after the new login is in the More menu.
        let recovery = choose(.failed(Self.expiredToken))
        #expect(recovery == PostRecovery(reason: "Mastodon did not accept the login.", action: .logInToRetry,
                                         retryAfterLogin: .retry))
        #expect(recovery.action.title == "Log In to Retry…")
    }

    @Test func theNotLoggedInErrorLogsInToRetry() {
        let error = NotLoggedIn(site: .bluesky).errorDescription!
        let recovery = choose(.failed(error), on: .bluesky)
        #expect(recovery.action == .logInToRetry)
        #expect(recovery.retryAfterLogin == .retry)
        #expect(recovery.reason == "Bluesky did not accept the login.")
    }

    @Test func aFailedReplyRetriesOnlyTheReply() {
        #expect(choose(.replyFailed(Self.serverError)) == PostRecovery(reason: Self.serverError, action: .retryReply))
        #expect(choose(.replyFailed(Self.serverError)).action.title == "Post the Reply Again")
        #expect(choose(.replyFailed(nil)).reason == "The reply with the links did not go out.")
        #expect(choose(.replyFailed(Self.expiredToken)).retryAfterLogin == .retryReply)
    }

    @Test func noCaptionOpensTheShareScreen() {
        #expect(choose(.failed(Self.serverError), needsShareScreen: true).action == .openShare)
        #expect(choose(.notFinished, needsShareScreen: true).action == .openShare)
        #expect(choose(.failed(Self.expiredToken), needsShareScreen: true).retryAfterLogin == .openShare)
        // The login comes first: without it, the Share screen cannot post directly.
        #expect(choose(.failed(Self.serverError), loggedIn: false, needsShareScreen: true).action == .logInToRetry)
    }

    @Test func anUnfinishedPostRetriesAndKeepsItsWarning() {
        let warning = SitePostStatus.notFinishedHelp(.mastodon)
        #expect(choose(.notFinished) == PostRecovery(reason: warning, action: .retry, retryAfterLogin: nil))
        let noLogin = choose(.notFinished, loggedIn: false)
        #expect(noLogin.action == .logInToRetry)
        #expect(noLogin.reason == warning + " Not logged in to Mastodon.")
    }

    @Test func aBrowserSitePostsAgainInABrowser() {
        #expect(choose(.failed("No"), on: .threads, loggedIn: false) == PostRecovery(reason: "No", action: .postInBrowser))
        #expect(choose(.notFinished, on: .x, loggedIn: false).action.title == "Post Again…")
    }

    @Test func theShareRowNamesALoginProblemBesideFailed() {
        func short(_ status: SitePostStatus, on site: SocialSite = .mastodon, loggedIn: Bool = true) -> String? {
            PostRecovery.shortReason(for: status, on: site, isLoggedIn: loggedIn)
        }
        #expect(short(.failed(Self.serverError), loggedIn: false) == "Not logged in")
        #expect(short(.replyFailed(nil), on: .bluesky, loggedIn: false) == "Not logged in")
        #expect(short(.failed(Self.expiredToken)) == "Login not accepted")
        // The error of the site stays in the help, so the row stays short.
        #expect(short(.failed(Self.serverError)) == nil)
        // A browser site has no login, and a post that is online has no reason.
        #expect(short(.failed("No"), on: .threads, loggedIn: false) == nil)
        #expect(short(.posted(nil), loggedIn: false) == nil)
        #expect(short(.notFinished, loggedIn: false) == nil)
    }

    @Test func onlyLoginErrorsAreLoginErrors() {
        #expect(PostRecovery.isLoginError(Self.expiredToken, site: .mastodon))
        #expect(PostRecovery.isLoginError("bsky.social: Invalid identifier or password (HTTP 401)", site: .bluesky))
        #expect(PostRecovery.isLoginError("mastodon.example replied with HTTP 401.", site: .mastodon))
        #expect(!PostRecovery.isLoginError(Self.serverError, site: .mastodon))
        #expect(!PostRecovery.isLoginError("mastodon.example replied with HTTP 500.", site: .mastodon))
        #expect(!PostRecovery.isLoginError("mastodon.example replied with HTTP 4010.", site: .mastodon))
        // The text of another site is not a login error for this site.
        #expect(!PostRecovery.isLoginError(NotLoggedIn(site: .bluesky).errorDescription!, site: .mastodon))
    }
}
