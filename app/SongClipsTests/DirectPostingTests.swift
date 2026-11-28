import Foundation
import Testing
@testable import SongClips

/// The thread, its library records and the Share screen with direct posting. The posts go to
/// `FakePoster`.
@MainActor @Suite("Direct posting")
struct DirectPostingTests {
    private func library(links: String? = "🎵 A — S\n\nSpotify: https://open.spotify.com/track/1") throws -> (AppDatabase, Int64) {
        let db = try AppDatabase.inMemory()
        let song = try db.saveSong(Song(artist: "A", title: "S"))
        let clip = Clip(songId: song.id!, startSeconds: 0, lengthSeconds: 30, caption: links)
        let saved = try db.insertClip(clip, renders: [
            Render(clipId: 0, kind: .video, format: "9:16", path: "clips/X/a.mp4", width: 1080, height: 1920),
            Render(clipId: 0, kind: .cover, path: "clips/X/a.jpg"),
        ])
        return (db, saved.clip.id!)
    }

    private func summary(_ db: AppDatabase, _ id: Int64) throws -> ClipSummary {
        try #require(try db.clipSummary(id: id))
    }

    // MARK: Thread

    @Test func threadHasTheCaptionVideoReplyAndCover() throws {
        let (db, id) = try library()
        let thread = try #require(ClipThread.make(summary: try summary(db, id), draft: ShareDraft(caption: "  Hi  ", addLinks: true)))
        #expect(thread.caption == "Hi")
        #expect(thread.video == AppInfo.fileURL(forLibraryPath: "clips/X/a.mp4"))
        #expect(thread.videoSize == PixelSize(width: 1080, height: 1920))
        #expect(thread.reply == "🎵 A — S\n\nSpotify: https://open.spotify.com/track/1")
        #expect(thread.cover == AppInfo.fileURL(forLibraryPath: "clips/X/a.jpg"))

        let noLinks = try #require(ClipThread.make(summary: try summary(db, id), draft: ShareDraft(caption: "Hi", addLinks: false)))
        #expect(noLinks.reply == nil)
    }

    @Test func remoteIdsUseTheFormOfTheOldLog() throws {
        let remote = RemotePost(url: "https://bsky.app/x", ids: ["uri": "at://did:plc:a/app.bsky.feed.post/1", "cid": "c"])
        #expect(remote.remoteIdJSON == #"{"cid":"c","uri":"at://did:plc:a/app.bsky.feed.post/1"}"#)
        let post = Post(clipId: 1, platform: "bluesky", status: .posted, url: "https://bsky.app/x", remoteId: remote.remoteIdJSON)
        #expect(RemotePost(post) == remote)
        #expect(RemotePost(Post(clipId: 1, platform: "x", status: .marked)) == nil)
    }

    @Test func postingKeepsBothPartsInTheLibrary() async throws {
        let (db, id) = try library()
        let poster = FakePoster()
        let thread = try #require(ClipThread.make(summary: try summary(db, id), draft: ShareDraft(caption: "Hi", addLinks: true)))
        let date = Date(timeIntervalSince1970: 1_000)
        try await ThreadPosting(database: db, now: { date }).post(thread, clipId: id, existing: [], with: poster) { _ in }

        let posts = try summary(db, id).posts(on: .bluesky)
        #expect(posts.map(\.part) == [1, 2])
        #expect(posts.allSatisfy { $0.status == .posted && $0.postedAt == date })
        #expect(posts[0].url == "https://example.test/post/1")
        #expect(posts[1].remoteId == #"{"cid":"c2","uri":"at://did:plc:test/app.bsky.feed.post/2"}"#)
        #expect(await poster.replies.first?.ids["cid"] == "c1", "The reply goes under post 1")
    }

    @Test func aFailedReplyIsSentAgainAlone() async throws {
        let (db, id) = try library()
        let poster = FakePoster()
        await poster.fail(reply: FakeError())
        let thread = try #require(ClipThread.make(summary: try summary(db, id), draft: ShareDraft(caption: "Hi", addLinks: true)))
        let posting = ThreadPosting(database: db)

        await #expect(throws: FakeError.self) {
            try await posting.post(thread, clipId: id, existing: [], with: poster) { _ in }
        }
        var posts = try summary(db, id).posts(on: .bluesky)
        #expect(posts.map(\.status) == [.posted, .failed])
        #expect(posts[1].error == "The fake site refused the post.")

        await poster.fail()
        try await posting.post(thread, clipId: id, existing: posts, with: poster) { _ in }
        posts = try summary(db, id).posts(on: .bluesky)
        #expect(posts.map(\.status) == [.posted, .posted])
        #expect(await poster.clips.count == 1, "The clip went out one time only")
    }

    @Test func aFailedClipPostIsRecorded() async throws {
        let (db, id) = try library()
        let poster = FakePoster()
        await poster.fail(clip: FakeError())
        let thread = try #require(ClipThread.make(summary: try summary(db, id), draft: ShareDraft(caption: "Hi", addLinks: true)))
        await #expect(throws: FakeError.self) {
            try await ThreadPosting(database: db).post(thread, clipId: id, existing: [], with: poster) { _ in }
        }
        let posts = try summary(db, id).posts(on: .bluesky)
        #expect(posts.map(\.status) == [.failed])
        #expect(try summary(db, id).postState == .needsAttention)
    }

    @Test func deleteRemovesTheReplyFirst() async throws {
        let (db, id) = try library()
        let poster = FakePoster()
        let thread = try #require(ClipThread.make(summary: try summary(db, id), draft: ShareDraft(caption: "Hi", addLinks: true)))
        let posting = ThreadPosting(database: db)
        try await posting.post(thread, clipId: id, existing: [], with: poster) { _ in }
        try await posting.delete(clipId: id, existing: try summary(db, id).posts(on: .bluesky), with: poster)
        #expect(await poster.deleted.map { $0.ids["cid"] } == ["c2", "c1"])
        #expect(try summary(db, id).posts(on: .bluesky).isEmpty)
    }

    // MARK: Share screen

    private func model(_ db: AppDatabase, _ id: Int64, accounts: FakeAccounts) throws -> (ShareModel, UserDefaults) {
        let name = "DirectPostingTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defaults.removePersistentDomain(forName: name)
        return (ShareModel(clipId: id, database: db, defaults: defaults, accounts: accounts), defaults)
    }

    @Test func aSiteWithALoginPostsDirectly() throws {
        let (db, id) = try library()
        let (model, _) = try model(db, id, accounts: FakeAccounts())
        model.draft = ShareDraft(caption: "Hi #NowPlaying", sites: [.bluesky, .mastodon, .x], addLinks: true)
        #expect(model.postsDirectly(.bluesky))
        #expect(!model.postsDirectly(.mastodon))
        #expect(model.directSites == [.bluesky])
        #expect(model.browserSites == [.mastodon, .x])
        // A direct post has the caption only. The links go in the reply, as short labels.
        #expect(model.count(on: .bluesky) == "Hi #NowPlaying".count)
        #expect(model.replyText(on: .bluesky) == "🎵 A — S\n\nListen: Spotify")
        #expect(model.replyCount(on: .bluesky) == 24)
        #expect(model.replyText(on: .mastodon) == nil)
        #expect(model.count(on: .mastodon) == SocialSite.mastodon.count(model.postText))
        #expect(model.plan == "Posts to Bluesky: the clip, then a reply with the links. Opens X. Mastodon is not logged in, so it opens in your browser.")

        model.draft.caption = String(repeating: "a", count: 301)
        #expect(model.isTooLong(on: .bluesky))
        #expect(model.plan == "The text is too long for Bluesky and X.")
    }

    @Test func withoutALoginTheSiteOpensInABrowser() throws {
        let (db, id) = try library()
        let (model, _) = try model(db, id, accounts: FakeAccounts(names: [:]))
        model.draft = ShareDraft(caption: "Hi", sites: [.bluesky])
        #expect(!model.postsDirectly(.bluesky))
        #expect(model.browserSites == [.bluesky])
        #expect(model.plan == "Bluesky is not logged in, so it opens in your browser.")
        #expect(model.count(on: .bluesky) == model.postText.count)
    }

    @Test func postSelectedPostsAndRecordsTheThread() async throws {
        let (db, id) = try library()
        let accounts = FakeAccounts()
        let (model, _) = try model(db, id, accounts: accounts)
        model.draft = ShareDraft(caption: "Hi", sites: [.bluesky, .x], addLinks: true)
        await model.postSelected()

        #expect(model.errorMessage == nil)
        #expect(model.message == "Posted to Bluesky.")
        #expect(model.working.isEmpty)
        #expect(await accounts.poster.clips.first?.caption == "Hi")
        #expect(model.summary?.posts(on: .bluesky).map(\.status) == [.posted, .posted])
        #expect(!model.needsPost(on: .bluesky))
        #expect(model.directSites.isEmpty)
        #expect(model.sitesToPost == [.x], "X is not posted, so it still opens")
        #expect(model.canDelete(on: .bluesky))
        #expect(try db.clipSummary(id: id)?.clip.shareDraft != nil, "Posting saves the draft")

        await model.deletePosts(on: .bluesky)
        #expect(model.summary?.posts(on: .bluesky).isEmpty == true)
        #expect(model.needsPost(on: .bluesky))
    }

    @Test func aFailedPostShowsTheErrorAndCanGoAgain() async throws {
        let (db, id) = try library()
        let accounts = FakeAccounts()
        await accounts.poster.fail(reply: FakeError())
        let (model, _) = try model(db, id, accounts: accounts)
        model.draft = ShareDraft(caption: "Hi", sites: [.bluesky], addLinks: true)
        await model.postSelected()
        #expect(model.errorMessage == "Bluesky: The fake site refused the post.")
        #expect(model.needsPost(on: .bluesky), "The reply is missing")

        await accounts.poster.fail()
        await model.post(on: .bluesky)
        #expect(!model.needsPost(on: .bluesky))
        #expect(await accounts.poster.clips.count == 1)
    }

    @Test func aTooLongCaptionIsNotPosted() async throws {
        let (db, id) = try library()
        let accounts = FakeAccounts()
        let (model, _) = try model(db, id, accounts: accounts)
        model.draft = ShareDraft(caption: String(repeating: "a", count: 301), sites: [.bluesky])
        await model.postSelected()
        #expect(await accounts.poster.clips.isEmpty)
        #expect(model.summary?.posts(on: .bluesky).isEmpty == true)
    }

    @Test func aMarkedPostIsNotPostedAgain() throws {
        let (db, id) = try library()
        try db.markPosted(clipId: id, site: .bluesky)
        let (model, _) = try model(db, id, accounts: FakeAccounts())
        model.draft = ShareDraft(caption: "Hi", sites: [.bluesky])
        #expect(!model.needsPost(on: .bluesky))
        #expect(!model.canDelete(on: .bluesky), "The app did not make this post, so it cannot delete it")
    }

    // MARK: Keychain

    @Test func keychainKeepsAndDeletesASecret() throws {
        // A separate service name, so the test does not touch the logins of the app.
        let store = KeychainStore(service: "io.github.mintshows.SongClips.tests.\(UUID().uuidString)")
        defer { try? store.deleteSecret(for: "test") }
        #expect(try store.secret(for: "test") == nil)
        try store.setSecret("one", for: "test")
        try store.setSecret("two", for: "test")
        #expect(try store.secret(for: "test") == "two")
        try store.deleteSecret(for: "test")
        #expect(try store.secret(for: "test") == nil)
    }
}
