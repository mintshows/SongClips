import AppKit
import Testing
@testable import SongClips

@Suite("Post in browser")
struct BrowserTests {
    // MARK: Post addresses

    @Test(arguments: [
        (SocialSite.x, "https://x.com/someone/status/1861234567890"),
        (.x, "https://twitter.com/someone/status/1"),
        (.threads, "https://www.threads.com/@someone/post/DCabc123"),
        (.threads, "https://www.threads.net/@someone/post/DCabc123"),
        (.instagram, "https://www.instagram.com/p/DCabc123/"),
        (.instagram, "https://www.instagram.com/reel/DCabc123/"),
        (.tiktok, "https://www.tiktok.com/@someone/video/7441234567890123456"),
        (.facebook, "https://www.facebook.com/someone/posts/pfbid0abc"),
        (.facebook, "https://www.facebook.com/reel/123456"),
        (.facebook, "https://www.facebook.com/watch?v=123456"),
        (.bluesky, "https://bsky.app/profile/someone.bsky.social/post/3lbabc"),
        (.mastodon, "https://mstdn.social/@someone/113512345678"),
    ])
    func postAddresses(site: SocialSite, address: String) throws {
        #expect(site.isPostURL(try #require(URL(string: address))))
    }

    @Test(arguments: [
        (SocialSite.x, "https://x.com/home"),
        (.x, "https://x.com/compose/post"),
        (.x, "https://example.com/someone/status/1"),
        (.threads, "https://www.threads.com/"),
        (.instagram, "https://www.instagram.com/someone/"),
        (.tiktok, "https://www.tiktok.com/@someone"),
        (.tiktok, "https://www.tiktok.com/tiktokstudio/upload"),
        (.tiktok, "https://example.com/@someone/video/1"),
        (.facebook, "https://www.facebook.com/"),
        (.bluesky, "https://bsky.app/profile/someone.bsky.social"),
        (.mastodon, "https://mstdn.social/@someone"),
    ])
    func otherAddresses(site: SocialSite, address: String) throws {
        #expect(!site.isPostURL(try #require(URL(string: address))))
    }

    @Test func builtInSitesAreTheBrowserOnlySites() {
        #expect(SocialSite.builtInBrowserSites == [.x, .threads, .instagram, .tiktok, .facebook])
        #expect(!SocialSite.bluesky.usesBuiltInBrowser)
        #expect(SocialSite.allCases.allSatisfy { $0.homeURL != nil })
    }

    // MARK: Upload and identity

    @Test func uploadGivesTheClipOnlyWhenItExists() {
        let clip = URL(filePath: "/clips/a.mp4")
        func file(_ clip: URL?, directories: Bool = false, host: String? = "x.com", exists: Bool = true) -> URL? {
            UploadChoice.file(for: clip, allowsDirectories: directories, originHost: host, site: .x, exists: { _ in exists })
        }
        #expect(file(clip) == clip)
        #expect(file(clip, host: "upload.x.com") == clip)
        #expect(file(clip, host: "twitter.com") == clip)
        #expect(file(clip, exists: false) == nil)
        #expect(file(clip, directories: true) == nil)
        #expect(file(nil) == nil)
    }

    /// #187: a page that is not on the site of the tab never gets the clip.
    @Test(arguments: ["evil.example", "x.com.evil.example", "notx.com", "ads.doubleclick.net", "", nil] as [String?])
    func otherPagesDoNotGetTheClip(host: String?) {
        let clip = URL(filePath: "/clips/a.mp4")
        #expect(UploadChoice.file(for: clip, allowsDirectories: false, originHost: host, site: .x, exists: { _ in true }) == nil)
    }

    @Test func eachBuiltInSiteOwnsItsHosts() {
        #expect(SocialSite.threads.owns(host: "www.threads.net"))
        #expect(SocialSite.instagram.owns(host: "WWW.Instagram.com"))
        #expect(SocialSite.tiktok.owns(host: "www.tiktok.com"))
        #expect(SocialSite.facebook.owns(host: "upload.facebook.com"))
        #expect(!SocialSite.facebook.owns(host: "facebook.com.example"))
        #expect(!SocialSite.x.owns(host: "instagram.com"))
        #expect(!SocialSite.mastodon.owns(host: "mastodon.social"))
        for site in SocialSite.builtInBrowserSites {
            #expect(!site.domains.isEmpty)
            #expect(site.owns(host: site.homeURL?.host()), "\(site) owns its home page")
        }
    }

    /// #187: a new window opens in the app only for the sites and the Apple and Google logins.
    @Test(arguments: [
        ("https://appleid.apple.com/auth/authorize?x=1", PopupPolicy.Decision.inApp),
        ("https://accounts.google.com/o/oauth2", .inApp),
        ("https://www.facebook.com/login", .inApp),
        ("https://x.com/i/flow/login", .inApp),
        ("about:blank", .inApp),
        ("https://evil.example/x.com/login", .defaultBrowser),
        ("http://apple.com.evil.example/", .defaultBrowser),
        ("https://t.co/abc", .defaultBrowser),
        ("file:///Applications/Calculator.app", .ignore),
        ("javascript:alert(1)", .ignore),
        ("customscheme://open", .ignore),
    ])
    func popupDecisions(address: String, expected: PopupPolicy.Decision) throws {
        #expect(PopupPolicy.decision(for: try #require(URL(string: address))) == expected)
    }

    @Test func popupsAndAlertsShowTheRealHost() {
        #expect(PopupPolicy.decision(for: nil) == .inApp)
        #expect(PopupPolicy.title(for: URL(string: "https://appleid.apple.com/auth"), site: .x) == "appleid.apple.com – X")
        #expect(PopupPolicy.title(for: nil, site: .threads) == "Threads")
        #expect(PopupPolicy.alertTitle(host: "ads.example", site: .x) == "ads.example says")
        #expect(PopupPolicy.alertTitle(host: "", site: .x) == "X")
    }

    @Test func userAgentNamesSafari() {
        #expect(BrowserIdentity.safariVersion(bundle: nil) == "18.0")
        let version = BrowserIdentity.safariVersion()
        #expect(version.wholeMatch(of: /\d+\.\d+/) != nil)
        #expect(BrowserIdentity.applicationName == "Version/\(version) Safari/605.1.15")
    }

    // MARK: Model

    private func libraryWithClip(draft: ShareDraft? = nil) throws -> (AppDatabase, ClipSummary) {
        let db = try AppDatabase.inMemory()
        let song = try db.saveSong(Song(artist: "A", title: "S"))
        var clip = Clip(songId: song.id!, startSeconds: 0, lengthSeconds: 30, caption: "🎵 A — S\n\nSpotify: https://s/1")
        clip.shareDraft = draft?.json
        let saved = try db.insertClip(clip, renders: [Render(clipId: 0, kind: .video, path: "clips/X/a.mp4")])
        return (db, try #require(try db.clipSummary(id: saved.clip.id!)))
    }

    @MainActor @Test func openChoosesTheSiteAndTheClip() throws {
        let (db, summary) = try libraryWithClip(draft: ShareDraft(caption: "Hi", addLinks: true))
        let model = BrowserModel(database: db)
        model.open(.threads, url: URL(string: "about:blank")!, clipId: summary.clip.id!, summaries: [summary])
        #expect(model.selectedSite == .threads)
        #expect(model.clip == summary)
        #expect(model.postText == "Hi\n\n🎵 A — S\n\nSpotify: https://s/1")
        // Every tab gives the site this clip when the site asks for a file.
        #expect(model.tab(for: .threads).fileForUpload == AppInfo.fileURL(forLibraryPath: "clips/X/a.mp4"))
        #expect(model.tab(for: .x).fileForUpload == model.videoURL)
    }

    @MainActor @Test func aDeletedClipIsLetGo() throws {
        let (db, summary) = try libraryWithClip()
        let model = BrowserModel(database: db)
        model.choose(summary)
        model.update(summaries: [])
        #expect(model.clipId == nil)
        #expect(model.clip == nil)
        #expect(model.postText.isEmpty)
    }

    @MainActor @Test func clipMenuChoosesAClipOrNone() throws {
        let (db, summary) = try libraryWithClip()
        let model = BrowserModel(database: db)
        model.choose(clipId: summary.clip.id, in: [summary])
        #expect(model.clip == summary)
        #expect(BrowserModel.menuTitle(of: summary) == "A – S")
        model.choose(clipId: nil, in: [summary])
        #expect(model.clipId == nil)
        #expect(model.clip == nil)
        model.choose(clipId: 999, in: [summary])
        #expect(model.clipId == nil)
    }

    @MainActor @Test func clipMenuKeepsAnOlderChosenClip() throws {
        let (db, summary) = try libraryWithClip()
        let model = BrowserModel(database: db)
        var newer = summary
        newer.clip.id = 1000
        #expect(model.menuClips(from: [newer, summary], limit: 1).map(\.clip.id) == [1000])
        model.choose(summary)
        #expect(model.menuClips(from: [newer, summary], limit: 1).map(\.clip.id) == [1000, summary.clip.id])
        #expect(model.menuClips(from: [summary, newer], limit: 1).map(\.clip.id) == [summary.clip.id])
    }

    @MainActor @Test func theClipMenuWithNoClipSaysWhatToDo() {
        #expect(BrowserModel.noClipTitle == "Choose a Clip…")
        #expect(BrowserModel.noClipHint == "Choose a clip, then open a site to post it.")
    }

    @MainActor @Test func theSubtitleNamesTheChosenClip() throws {
        let (_, summary) = try libraryWithClip()
        #expect(BrowserModel.subtitle(for: summary) == "A – S")
        #expect(BrowserModel.subtitle(for: nil) == "No clip chosen")
    }

    /// #168: the post steps follow what you did for the chosen clip on the selected site.
    @MainActor @Test func thePostStepsFollowTheWork() throws {
        let (db, summary) = try libraryWithClip(draft: ShareDraft(caption: "Hi"))
        let model = BrowserModel(database: db)
        #expect(model.currentStep(on: .x) == nil, "No clip, no steps")
        model.choose(summary)
        #expect(model.currentStep(on: .x) == .pasteText)

        let pasteboard = NSPasteboard(name: .init("BrowserTests-\(UUID().uuidString)"))
        defer { pasteboard.releaseGlobally() }
        model.copyText(to: pasteboard)
        #expect(model.isDone(.pasteText, on: .x))
        #expect(model.currentStep(on: .x) == .addVideo)

        // The site asked for a file, and the tab gave it the video of the clip.
        model.tab(for: .x).gaveFile = model.videoURL
        #expect(model.isDone(.addVideo, on: .x))
        #expect(!model.isDone(.addVideo, on: .threads), "Each site has its own tab")
        #expect(model.currentStep(on: .x) == .markPosted)

        model.markPosted(on: .x, url: "")
        model.update(summaries: try db.clipSummaries())
        #expect(model.isDone(.markPosted, on: .x))
        #expect(model.currentStep(on: .x) == nil)
    }

    /// #181: one line under the steps says what to do next.
    @MainActor @Test func theHintSaysWhatToDoNext() throws {
        let (db, summary) = try libraryWithClip(draft: ShareDraft(caption: "Hi"))
        let model = BrowserModel(database: db)
        #expect(model.stepHint(on: .x).isEmpty, "No clip, no hint")
        model.choose(summary)
        #expect(!model.isSkipped(.pasteText))
        #expect(model.stepHint(on: .facebook).hasPrefix("Click Copy Text."))

        let pasteboard = NSPasteboard(name: .init("BrowserTests-\(UUID().uuidString)"))
        defer { pasteboard.releaseGlobally() }
        model.copyText(to: pasteboard)
        #expect(model.stepHint(on: .facebook) == "In the new post, click Photo/Video. The app gives Facebook this clip. You do not choose a file.")

        model.tab(for: .x).gaveFile = model.videoURL
        #expect(model.stepHint(on: .x).hasPrefix("Click Post on X."))
        model.markPosted(on: .x, url: "")
        model.update(summaries: try db.clipSummaries())
        #expect(model.stepHint(on: .x) == "Posted on X. The Library shows the post.")
    }

    /// #180: on X and Threads, the tab opens a new post with the text in it.
    @MainActor @Test func xAndThreadsGetTheTextInANewPost() throws {
        let (db, summary) = try libraryWithClip(draft: ShareDraft(caption: "Hi & more"))
        let model = BrowserModel(database: db)
        #expect(model.composeURL(on: .x) == nil, "No clip, no new post")
        model.choose(summary)

        let url = try #require(model.composeURL(on: .x))
        #expect(url.host() == "x.com")
        #expect(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first?.value == "Hi & more")
        #expect(model.composeURL(on: .threads)?.host() == "www.threads.com")
        #expect(model.composeURL(on: .instagram) == nil)
        #expect(model.composeURL(on: .facebook) == nil)

        #expect(model.stepHint(on: .x).hasPrefix("Click New Post with Text."))
        #expect(model.stepHint(on: .facebook).hasPrefix("Click Copy Text."))
        #expect(!model.hasFilledText(on: .x))
        #expect(model.currentStep(on: .x) == .pasteText)
    }

    /// #180: a post opened from Post Song Clip has the text, so step 1 is done on that site only.
    @MainActor @Test func aPostFromTheShareWindowHasTheText() throws {
        let (db, summary) = try libraryWithClip(draft: ShareDraft(caption: "Hi"))
        let model = BrowserModel(database: db)
        model.open(.x, url: URL(string: "about:blank")!, clipId: summary.clip.id!, summaries: [summary])
        #expect(model.hasFilledText(on: .x))
        #expect(model.isDone(.pasteText, on: .x))
        #expect(model.currentStep(on: .x) == .addVideo)
        #expect(model.stepHint(on: .x).hasPrefix("The new post has the text. In the new post"))
        #expect(!model.hasFilledText(on: .threads))

        // Facebook does not take the text, so the user must still paste it.
        model.open(.facebook, url: URL(string: "about:blank")!, clipId: summary.clip.id!, summaries: [summary])
        #expect(!model.hasFilledText(on: .facebook))
        #expect(model.currentStep(on: .facebook) == .pasteText)

        // Another clip has not had its text put in a post.
        let other = try db.insertClip(Clip(songId: summary.song.id!, startSeconds: 5, lengthSeconds: 10, caption: "B"), renders: [])
        model.choose(try #require(try db.clipSummary(id: other.clip.id!)))
        #expect(!model.hasFilledText(on: .x))
    }

    /// #181: a clip with no caption and no links has nothing to paste. Step 1 is skipped, not done.
    @MainActor @Test func aClipWithNoTextSkipsStepOne() throws {
        let (db, summary) = try libraryWithClip(draft: ShareDraft(caption: ""))
        let model = BrowserModel(database: db)
        model.choose(summary)
        #expect(model.postText.isEmpty)
        #expect(model.isSkipped(.pasteText))
        #expect(!model.isSkipped(.addVideo))
        #expect(model.currentStep(on: .x) == .addVideo)
        #expect(model.stepHint(on: .x).hasPrefix("This clip has no text. Write the post on X. In the new post"))
    }

    @Test func eachBrowserSiteSaysWhereToAddTheVideo() {
        for site in SocialSite.allCases {
            #expect(site.mediaButtonHint.hasPrefix("In the new") || site.mediaButtonHint.hasPrefix("Click"))
            #expect(site.mediaButtonHint.hasSuffix("."))
        }
        #expect(SocialSite.facebook.mediaButtonHint == "In the new post, click Photo/Video.")
    }

    @MainActor @Test func markPostedKeepsTheAddress() throws {
        let (db, summary) = try libraryWithClip()
        let model = BrowserModel(database: db)
        model.choose(summary)
        #expect(model.suggestedPostURL(for: .x).isEmpty)
        model.markPosted(on: .x, url: "  https://x.com/me/status/9  ")
        model.markPosted(on: .instagram, url: "")
        model.update(summaries: try db.clipSummaries())
        #expect(model.isPosted(on: .x))
        #expect(model.post(on: .x)?.url == "https://x.com/me/status/9")
        #expect(model.post(on: .instagram)?.url == nil)
        model.unmarkPosted(on: .x)
        model.update(summaries: try db.clipSummaries())
        #expect(!model.isPosted(on: .x))
    }

    @MainActor @Test func shareScreenOpensBrowserSitesInTheApp() throws {
        let (db, summary) = try libraryWithClip(draft: ShareDraft(caption: "Hi", sites: [.threads, .x], addLinks: true))
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("BrowserTests-\(UUID().uuidString)"))
        defer { pasteboard.releaseGlobally() }
        let log = OpenLog()
        let action = OpenBrowserTabAction { site, url, _ in log.items.append((site, url)) }

        let share = ShareModel(clipId: summary.clip.id!, database: db, accounts: FakeAccounts(names: [:]))
        share.openSelected(inApp: action, pasteboard: pasteboard)
        // The first checked site opens last, so its tab shows.
        #expect(log.items.map(\.0) == [.x, .threads])
        #expect(log.items.allSatisfy { $0.1.query()?.contains("text=Hi") == true })
        #expect(pasteboard.string(forType: .string)?.hasPrefix("Hi\n\n") == true)
        #expect(share.opened == [.x, .threads])
    }
}

/// The sites that the Share screen opened in the app.
@MainActor private final class OpenLog {
    var items: [(SocialSite, URL)] = []
}
