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
        #expect(recovery == PostRecovery(cause: nil, action: .retry, then: nil))
        #expect(recovery.action.title == "Retry")
    }

    @Test func aNetworkErrorRetries() {
        #expect(choose(.failed(URLError(.timedOut).localizedDescription)).action == .retry)
        #expect(choose(.failed(URLError(.notConnectedToInternet).localizedDescription)).action == .retry)
        #expect(choose(.failed(nil)).action == .retry)
    }

    @Test func aMissingLoginLogsIn() {
        // The error says the server. The cause now is the missing login, so the line says that.
        let recovery = choose(.failed(Self.serverError), loggedIn: false)
        #expect(recovery == PostRecovery(cause: "Log in to Mastodon to post directly.", action: .logIn, then: nil))
        #expect(recovery.action.title == "Log In…")
    }

    @Test func anExpiredLoginLogsInThenRetries() {
        let recovery = choose(.failed(Self.expiredToken))
        #expect(recovery.action == .logIn)
        #expect(recovery.then == .retry)
        #expect(recovery.cause == "Mastodon did not accept the login. Log in again, then retry.")
    }

    @Test func theNotLoggedInErrorLogsIn() {
        let error = NotLoggedIn(site: .bluesky).errorDescription!
        let recovery = choose(.failed(error), on: .bluesky)
        #expect(recovery.action == .logIn)
        #expect(recovery.then == .retry)
    }

    @Test func aFailedReplyRetriesOnlyTheReply() {
        #expect(choose(.replyFailed(Self.serverError)).action == .retryReply)
        #expect(choose(.replyFailed(Self.serverError)).action.title == "Post the Reply Again")
        #expect(choose(.replyFailed(Self.expiredToken)).then == .retryReply)
    }

    @Test func noCaptionOpensTheShareScreen() {
        #expect(choose(.failed(Self.serverError), needsShareScreen: true).action == .openShare)
        #expect(choose(.notFinished, needsShareScreen: true).action == .openShare)
        // The login comes first: without it, the Share screen cannot post directly.
        #expect(choose(.failed(Self.serverError), loggedIn: false, needsShareScreen: true).action == .logIn)
    }

    @Test func anUnfinishedPostRetries() {
        #expect(choose(.notFinished) == PostRecovery(cause: nil, action: .retry, then: nil))
        #expect(choose(.notFinished, loggedIn: false).action == .logIn)
    }

    @Test func aBrowserSitePostsAgainInABrowser() {
        #expect(choose(.failed("No"), on: .threads, loggedIn: false) == PostRecovery(cause: nil, action: .postInBrowser, then: nil))
        #expect(choose(.notFinished, on: .x, loggedIn: false).action.title == "Post Again…")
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
