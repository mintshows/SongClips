import AppKit
import Testing
@testable import SongClips

@Suite("Share screen")
struct ShareTests {
    // MARK: Counts

    @Test func blueskyCountsVisibleCharacters() {
        #expect(SocialSite.bluesky.count("héllo 👋🏽") == 7)
        #expect(SocialSite.threads.count("👨‍👩‍👧") == 1)
    }

    @Test func mastodonCountsALinkAs23() {
        let text = "Listen: https://open.spotify.com/track/1234567890abcdefghij"
        #expect(SocialSite.mastodon.count(text) == "Listen: ".count + 23)
    }

    @Test func xWeightsLinksEmojiAndCJK() {
        #expect(SocialSite.x.count("abc") == 3)
        #expect(SocialSite.x.count("日本") == 4)
        #expect(SocialSite.x.count("🎵") == 2)
        #expect(SocialSite.x.count("👨‍👩‍👧") == 2)
        #expect(SocialSite.x.count("— “quoted”") == 10)
        #expect(SocialSite.x.count("https://x.com/a/very/long/path/that/is/long") == 23)
    }

    @Test func facebookShowsNoCount() {
        #expect(!SocialSite.facebook.showsCount)
        #expect(SocialSite.instagram.showsCount)
    }

    // MARK: Browser

    @Test func composeURLsEncodeTheText() throws {
        let text = "Love it & more #NowPlaying\nhttps://song.link/i/1?x=1"
        let url = try #require(SocialSite.x.composeURL(text: text, mastodonServer: ""))
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
        #expect(url.host() == "x.com")
        #expect(items?.first(where: { $0.name == "text" })?.value == text)
        #expect(items?.count == 1)
    }

    @Test func tiktokOpensTheStudioUploadPage() throws {
        let url = try #require(SocialSite.tiktok.composeURL(text: "a", mastodonServer: ""))
        #expect(url.absoluteString == "https://www.tiktok.com/tiktokstudio/upload")
        #expect(SocialSite.tiktok.homeURL == url)
        #expect(!SocialSite.tiktok.fillsInText)
        #expect(SocialSite.tiktok.name == "TikTok")
        #expect(SocialSite.tiktok.limit == 4_000)
        #expect(SocialSite.tiktok.count("Hi 👋🏽") == 4)
        #expect(SocialSite.tiktok.usesBuiltInBrowser)
    }

    @Test func mastodonUsesTheServerSetting() throws {
        #expect(SocialSite.mastodon.composeURL(text: "a", mastodonServer: "https://Hachyderm.io/")?.host() == "hachyderm.io")
        #expect(SocialSite.mastodon.composeURL(text: "a", mastodonServer: "")?.host() == MastodonServer.fallback)
        #expect(SocialSite.mastodon.composeURL(text: "a", mastodonServer: "not a server")?.host() == MastodonServer.fallback)
    }

    @Test(arguments: [
        ("mastodon.social", "mastodon.social"),
        (" https://Fosstodon.org/@someone ", "fosstodon.org"),
        ("@me@mas.to", "mas.to"),
    ])
    func serverNames(text: String, expected: String) {
        #expect(MastodonServer.normalized(text) == expected)
    }

    @Test func badServerNames() {
        #expect(MastodonServer.normalized("") == nil)
        #expect(MastodonServer.normalized("localhost") == nil)
        #expect(MastodonServer.normalized("a b.com") == nil)
    }

    // MARK: Hashtags

    @Test func hashtagsComeFromTheArtist() {
        #expect(Hashtags.tag(from: "Built to Spill") == "#BuiltToSpill")
        #expect(Hashtags.tag(from: "Sigur Rós") == "#SigurRós")
        #expect(Hashtags.tag(from: "!!!") == nil)
        #expect(Hashtags.suggestions(artist: "Khruangbin") == ["#NowPlaying", "#Khruangbin", "#SongOfTheDay", "#NewMusic"])
    }

    @Test func hashtagToggleAddsAndRemoves() {
        var caption = Hashtags.toggle("#NowPlaying", in: "Great song ")
        #expect(caption == "Great song #NowPlaying")
        caption = Hashtags.toggle("#NowPlaying", in: caption)
        #expect(caption == "Great song")
        #expect(Hashtags.toggle("#NowPlaying", in: "") == "#NowPlaying")
        // At the start of a line, and in another case.
        #expect(Hashtags.toggle("#NowPlaying", in: "Great\n#nowplaying #Khruangbin") == "Great\n#Khruangbin")
        // A longer tag that starts with the same text stays.
        #expect(Hashtags.toggle("#Now", in: "Hi #NowPlaying") == "Hi #NowPlaying #Now")
    }

    // MARK: Draft

    @Test func textAddsTheLinksPost() {
        let links = "🎵 A — S\n\nSpotify: https://open.spotify.com/track/A"
        var draft = ShareDraft(caption: "  Love this  ", addLinks: true)
        #expect(draft.text(linksPost: links) == "Love this\n\n" + links)
        #expect(draft.text(linksPost: nil) == "Love this")
        draft.addLinks = false
        #expect(draft.text(linksPost: links) == "Love this")
        #expect(ShareDraft(caption: "", addLinks: true).text(linksPost: links) == links)
    }

    /// #166: a new post has no streaming links until the person checks the box.
    @Test func theLinksAreOffForANewPost() throws {
        #expect(ShareDraft().addLinks == false)
        #expect(ShareDraft(caption: "Love this").text(linksPost: "Spotify: https://open.spotify.com/track/A") == "Love this")
        let name = "ShareTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        #expect(ShareDraft(json: nil, defaults: defaults).addLinks == false)
        // A draft from an older version with no links choice.
        #expect(ShareDraft(json: #"{"caption":"Hi","sites":["x"]}"#, defaults: defaults).addLinks == false)
        // A saved choice stays.
        #expect(ShareDraft(json: #"{"caption":"Hi","sites":["x"],"addLinks":true}"#, defaults: defaults).addLinks)
    }

    @Test func draftJSONRoundTripAndUnknownSites() throws {
        let draft = ShareDraft(caption: "Hi", sites: [.x, .bluesky], addLinks: false)
        #expect(ShareDraft(json: draft.json) == draft)
        let later = #"{"caption":"Hi","sites":["bluesky","myspace"],"addLinks":true}"#
        #expect(ShareDraft(json: later).sites == [.bluesky])
    }

    @Test func newDraftsUseTheSitesCheckedLast() throws {
        let name = "ShareTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        #expect(ShareDraft(json: nil, defaults: defaults).sites == SocialSite.defaultSelection)
        ShareDefaults.set([.instagram, .x], in: defaults)
        #expect(ShareDraft(json: nil, defaults: defaults).sites == [.x, .instagram])
        ShareDefaults.set([], in: defaults)
        #expect(ShareDraft(json: nil, defaults: defaults).sites.isEmpty)
    }

    // MARK: Library

    private func libraryWithClip() throws -> (AppDatabase, Int64) {
        let db = try AppDatabase.inMemory()
        let song = try db.saveSong(Song(artist: "A", title: "S"))
        let clip = try db.insertClip(Clip(songId: song.id!, startSeconds: 0, lengthSeconds: 30, caption: "links"))
        return (db, clip.id!)
    }

    @Test func draftIsSavedWithTheClip() throws {
        let (db, id) = try libraryWithClip()
        let draft = ShareDraft(caption: "Hello", sites: [.mastodon])
        try db.saveShareDraft(clipId: id, draft: draft)
        let summary = try #require(try db.clipSummary(id: id))
        #expect(ShareDraft(json: summary.clip.shareDraft) == draft)
    }

    @Test func markAndUnmarkPosted() throws {
        let (db, id) = try libraryWithClip()
        try db.markPosted(clipId: id, site: .x, url: "https://x.com/me/status/1")
        try db.savePost(Post(clipId: id, platform: "bluesky", status: .posted, url: "https://bsky.app/p/1"))
        var summary = try #require(try db.clipSummary(id: id))
        #expect(summary.post(on: .x)?.status == .marked)
        #expect(summary.post(on: .x)?.url == "https://x.com/me/status/1")
        #expect(summary.postState == .posted(sites: 2))

        try db.unmarkPosted(clipId: id, site: .x)
        // A direct post is not a mark, so it stays.
        try db.unmarkPosted(clipId: id, site: .bluesky)
        summary = try #require(try db.clipSummary(id: id))
        #expect(summary.post(on: .x) == nil)
        #expect(summary.post(on: .bluesky)?.status == .posted)
    }

    @MainActor @Test func modelSavesSitesAndCountsTheText() throws {
        let (db, id) = try libraryWithClip()
        let name = "ShareTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }

        let model = ShareModel(clipId: id, database: db, defaults: defaults, accounts: FakeAccounts(names: [:]))
        #expect(model.linksPost == "links")
        model.draft.caption = "Hi"
        model.draft.addLinks = true
        #expect(model.postText == "Hi\n\nlinks")
        #expect(model.count(on: .bluesky) == 9)
        model.setSelected(.x, true)
        model.setSelected(.bluesky, false)
        #expect(model.draft.sites == [.mastodon, .x])
        #expect(ShareDefaults.sites(in: defaults) == [.mastodon, .x])
        model.draft.caption = String(repeating: "a", count: 290)
        #expect(model.isTooLong(on: .x))
        #expect(model.plan.contains("too long for X"))

        model.saveDraft()
        let reopened = ShareModel(clipId: id, database: db, defaults: defaults, accounts: FakeAccounts(names: [:]))
        #expect(reopened.draft == model.draft)
    }

    @MainActor @Test func postedSitesAreNotOpenedAgain() throws {
        let (db, id) = try libraryWithClip()
        let model = ShareModel(clipId: id, database: db, accounts: FakeAccounts(names: [:]))
        model.draft.sites = [.bluesky, .mastodon, .x]
        try db.markPosted(clipId: id, site: .mastodon)
        try db.savePost(Post(clipId: id, platform: "x", status: .failed, error: "Too long"))
        // The model follows the library through observe(); here it reads the record again.
        let fresh = ShareModel(clipId: id, database: db, accounts: FakeAccounts(names: [:]))
        fresh.draft.sites = model.draft.sites
        #expect(fresh.sitesToPost == [.bluesky, .x])
        try db.markPosted(clipId: id, site: .bluesky)
        try db.markPosted(clipId: id, site: .x)
        let done = ShareModel(clipId: id, database: db, accounts: FakeAccounts(names: [:]))
        done.draft.sites = model.draft.sites
        #expect(done.sitesToPost.isEmpty)
        #expect(done.plan == "The clip is posted on all checked sites.")
    }

    @MainActor @Test func aSiteWithThePostIsNotChecked() throws {
        let (db, id) = try libraryWithClip()
        let name = "ShareTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        ShareDefaults.set([.bluesky, .mastodon, .x], in: defaults)
        try db.savePost(Post(clipId: id, platform: "bluesky", status: .posted, url: "https://bsky.app/p/1"))
        try db.markPosted(clipId: id, site: .x)
        try db.savePost(Post(clipId: id, platform: "mastodon", status: .failed, error: "No"))

        let model = ShareModel(clipId: id, database: db, defaults: defaults, accounts: FakeAccounts(names: [:]))
        // A failed post is still to do, so its site stays checked.
        #expect(model.draft.sites == [.mastodon])
        #expect(model.scope.done.isEmpty)
        // The sites for the next clip do not change, and the screen saves nothing by itself.
        #expect(ShareDefaults.sites(in: defaults) == [.bluesky, .mastodon, .x])
        model.saveDraft()
        #expect(try db.clipSummary(id: id)?.clip.shareDraft == nil)
        // The user can check a posted site again.
        model.setSelected(.bluesky, true)
        #expect(model.scope.done == [.bluesky])
    }

    @MainActor @Test func anUnchangedDraftIsNotSaved() throws {
        let (db, id) = try libraryWithClip()
        let model = ShareModel(clipId: id, database: db, accounts: FakeAccounts(names: [:]))
        model.saveDraft()
        #expect(try db.clipSummary(id: id)?.clip.shareDraft == nil)
        model.draft.caption = "Hi"
        model.saveDraft()
        #expect(try db.clipSummary(id: id)?.clip.shareDraft != nil)
    }

    @MainActor @Test func copyTextUsesThePasteboard() throws {
        let (db, id) = try libraryWithClip()
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("ShareTests-\(UUID().uuidString)"))
        defer { pasteboard.releaseGlobally() }
        let model = ShareModel(clipId: id, database: db, accounts: FakeAccounts(names: [:]))
        model.draft.caption = "Hi"
        model.draft.addLinks = true
        model.copyText(to: pasteboard)
        #expect(pasteboard.string(forType: .string) == "Hi\n\nlinks")
    }

    @Test func everySiteIconIsInTheAssetCatalog() {
        for site in SocialSite.allCases {
            #expect(NSImage(named: site.iconAssetName) != nil, "No asset \(site.iconAssetName)")
        }
    }
}
