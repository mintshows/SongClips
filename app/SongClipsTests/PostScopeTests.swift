import AppKit
import Testing
@testable import SongClips

/// The main button of the Share screen: its title, its footer text and the sites it acts on.
/// The posts go to `FakePoster`. The browser sites open through a fake action.
@MainActor @Suite("Post scope")
struct PostScopeTests {
    /// A scope where `posted` have the clip and `loggedIn` post directly.
    private func scope(_ checked: [SocialSite], posted: [SocialSite] = [], loggedIn: [SocialSite] = [],
                       tooLong: [SocialSite] = []) -> PostScope {
        PostScope(checked: checked, needsPost: { !posted.contains($0) }, postsDirectly: loggedIn.contains,
                  isTooLong: tooLong.contains)
    }

    // MARK: Labels

    @Test func noCheckedSite() {
        let scope = scope([])
        #expect(scope.title == "Post Song Clip")
        #expect(scope.sites.isEmpty)
        #expect(!scope.canRun)
        #expect(scope.summary == "Check the sites to post to.")
    }

    @Test func allCheckedSitesArePosted() {
        let scope = scope([.bluesky, .x], posted: [.bluesky, .x], loggedIn: [.bluesky])
        #expect(scope.title == "Post Song Clip")
        #expect(scope.done == [.bluesky, .x])
        #expect(!scope.canRun)
        #expect(scope.summary == "The clip is posted on all checked sites.")
    }

    @Test func oneDirectSite() {
        let scope = scope([.bluesky], loggedIn: [.bluesky])
        #expect(scope.title == "Post to Bluesky")
        #expect(scope.systemImage == "paperplane.fill")
        #expect(scope.direct == [.bluesky])
        #expect(scope.needsConfirmation)
        #expect(scope.canRun)
        #expect(scope.summary == "Posts to Bluesky.")
    }

    @Test func oneBrowserSite() {
        let scope = scope([.threads])
        #expect(scope.title == "Open Threads in Browser")
        #expect(scope.systemImage == "safari")
        #expect(scope.browser == [.threads])
        #expect(!scope.needsConfirmation)
        #expect(scope.summary == "Opens Threads.")
    }

    @Test func severalSitesActTogether() {
        let scope = scope([.x, .threads, .mastodon, .bluesky], loggedIn: [.bluesky, .mastodon])
        #expect(scope.title == "Post to 4 Sites")
        #expect(scope.sites == [.bluesky, .mastodon, .threads, .x])
        #expect(scope.direct == [.bluesky, .mastodon])
        #expect(scope.browser == [.threads, .x])
        #expect(scope.summary == "Posts to Bluesky and Mastodon. Opens Threads and X.")
    }

    @Test func severalBrowserSitesOpen() {
        let scope = scope([.threads, .x])
        #expect(scope.title == "Open 2 Sites in Browser")
        #expect(scope.systemImage == "safari")
    }

    @Test func aPostedSiteIsLeftOut() {
        // Bluesky and Mastodon are checked. Bluesky has the post, and Mastodon has no login.
        let scope = scope([.bluesky, .mastodon], posted: [.bluesky], loggedIn: [.bluesky])
        #expect(scope.sites == [.mastodon])
        #expect(scope.needsLogin == [.mastodon])
        #expect(scope.title == "Open Mastodon in Browser")
        #expect(scope.summary == "Mastodon is not logged in, so it opens in your browser. The clip is on Bluesky already.")
    }

    @Test func directSitesWithoutALoginOpenInTheBrowser() {
        let scope = scope([.bluesky, .mastodon, .x])
        #expect(scope.direct.isEmpty)
        #expect(scope.needsLogin == [.bluesky, .mastodon])
        #expect(scope.title == "Open 3 Sites in Browser")
        #expect(scope.summary == "Opens X. Bluesky and Mastodon are not logged in, so they open in your browser.")
    }

    @Test func browserTitlesSayThatABrowserOpens() {
        // One site, or several: no site gets a direct post, so the title names the browser.
        #expect(scope([.instagram]).title == "Open Instagram in Browser")
        #expect(scope([.facebook, .threads, .x]).title == "Open 3 Sites in Browser")
        // A site with a login posts directly, so the title stays "Post to …".
        #expect(scope([.mastodon], loggedIn: [.mastodon]).title == "Post to Mastodon")
        #expect(scope([.mastodon, .x], loggedIn: [.mastodon]).title == "Post to 2 Sites")
    }

    @Test func aTooLongDirectPostStopsTheButton() {
        #expect(!scope([.bluesky, .x], loggedIn: [.bluesky], tooLong: [.bluesky]).canRun)
        // A browser site can open with a long text. The site shows the limit.
        let browser = scope([.x], tooLong: [.x])
        #expect(browser.canRun)
        #expect(browser.summary == "The text is too long for X.")
    }

    // MARK: Share screen

    private func library() throws -> (AppDatabase, Int64) {
        let db = try AppDatabase.inMemory()
        let song = try db.saveSong(Song(artist: "A", title: "S"))
        let clip = Clip(songId: song.id!, startSeconds: 0, lengthSeconds: 30, caption: "🎵 A — S\n\nSpotify: https://s/1")
        let saved = try db.insertClip(clip, renders: [
            Render(clipId: 0, kind: .video, format: "9:16", path: "clips/X/a.mp4", width: 1080, height: 1920),
        ])
        return (db, saved.clip.id!)
    }

    private func model(_ db: AppDatabase, _ id: Int64, accounts: FakeAccounts) throws -> ShareModel {
        let name = "PostScopeTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defaults.removePersistentDomain(forName: name)
        return ShareModel(clipId: id, database: db, defaults: defaults, accounts: accounts)
    }

    @Test func theButtonActsOnEachCheckedSite() async throws {
        let (db, id) = try library()
        try db.markPosted(clipId: id, site: .facebook)
        let accounts = FakeAccounts(names: [.bluesky: "@tester.bsky.social", .mastodon: "@tester@mastodon.test"])
        let model = try model(db, id, accounts: accounts)
        model.draft = ShareDraft(caption: "Hi", sites: [.bluesky, .mastodon, .threads, .x, .facebook])
        #expect(model.scope.title == "Post to 4 Sites")

        let pasteboard = NSPasteboard(name: NSPasteboard.Name("PostScopeTests-\(UUID().uuidString)"))
        defer { pasteboard.releaseGlobally() }
        let log = OpenedSites()
        let action = OpenBrowserTabAction { site, _, _ in log.sites.append(site) }
        await model.postToCheckedSites(inApp: action, pasteboard: pasteboard)

        #expect(model.errorMessage == nil)
        #expect(await accounts.posters[.bluesky]?.clips.count == 1)
        #expect(await accounts.posters[.mastodon]?.clips.count == 1)
        #expect(Set(log.sites) == [.threads, .x], "Facebook has the post, so it does not open")
        #expect(!model.needsPost(on: .bluesky))
        #expect(!model.needsPost(on: .mastodon))
        #expect(model.scope.sites == [.threads, .x], "The browser sites wait for Mark as Posted")
    }

    @Test func eachRowShowsOneNextStep() async throws {
        let (db, id) = try library()
        let accounts = FakeAccounts()
        let model = try model(db, id, accounts: accounts)
        model.draft = ShareDraft(caption: "Hi", sites: [.bluesky, .mastodon, .threads])
        #expect(model.nextStep(on: .mastodon) == .logIn)
        #expect(model.nextStep(on: .bluesky) == nil)
        #expect(model.nextStep(on: .threads) == nil)
        #expect(model.nextStep(on: .x) == nil, "X is not checked")
        model.setSelected(.mastodon, false)
        #expect(model.nextStep(on: .mastodon) == nil, "Log In is not the next step of an unchecked site")

        let pasteboard = NSPasteboard(name: NSPasteboard.Name("PostScopeTests-\(UUID().uuidString)"))
        defer { pasteboard.releaseGlobally() }
        await model.postToCheckedSites(inApp: OpenBrowserTabAction { _, _, _ in }, pasteboard: pasteboard)
        #expect(model.nextStep(on: .threads) == .markPosted)
        #expect(model.nextStep(on: .bluesky) == .viewPost(try #require(URL(string: "https://example.test/post/1"))))
    }
}

/// The sites that the Share screen opened in the app.
@MainActor private final class OpenedSites {
    var sites: [SocialSite] = []
}
