import Foundation
import Testing
@testable import SongClips

/// Post history in the Library (issue #17): the state of each site, Retry, Delete Post and
/// Remove from History. The posts go to `FakePoster`.
@MainActor @Suite("Post history")
struct PostHistoryTests {
    private func library(draft: ShareDraft? = ShareDraft(caption: "Hi", sites: [.bluesky], addLinks: true),
                         posts: [Post] = []) throws -> (AppDatabase, Int64) {
        let db = try AppDatabase.inMemory()
        let song = try db.saveSong(Song(artist: "A", title: "S"))
        var clip = Clip(songId: song.id!, startSeconds: 0, lengthSeconds: 30,
                        caption: "🎵 A — S\n\nSpotify: https://open.spotify.com/track/1")
        clip.shareDraft = draft?.json
        let saved = try db.insertClip(clip, renders: [
            Render(clipId: 0, kind: .video, format: "9:16", path: "clips/X/a.mp4", width: 1080, height: 1920),
        ], posts: posts)
        return (db, saved.clip.id!)
    }

    private func summary(_ db: AppDatabase, _ id: Int64) throws -> ClipSummary {
        try #require(try db.clipSummary(id: id))
    }

    private func defaults() throws -> UserDefaults {
        let name = "PostHistoryTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    private static let part1 = Post(clipId: 0, platform: "bluesky", part: 1, status: .posted, url: "https://bsky.app/p/1",
                                    remoteId: #"{"cid":"c1","uri":"at://did:plc:test/app.bsky.feed.post/1"}"#,
                                    postedAt: Date(timeIntervalSince1970: 1_000))

    // MARK: Status

    @Test func eachSiteHasOneStatus() throws {
        let date = Date(timeIntervalSince1970: 1_000)
        let (db, id) = try library(posts: [
            Self.part1,
            Post(clipId: 0, platform: "bluesky", part: 2, status: .failed, error: "Too big"),
            Post(clipId: 0, platform: "mastodon", part: 1, status: .pending),
            Post(clipId: 0, platform: "x", part: 1, status: .marked, postedAt: date),
            Post(clipId: 0, platform: "threads", part: 1, status: .failed, error: "No"),
        ])
        let summary = try summary(db, id)
        #expect(summary.postedSites == [.bluesky, .mastodon, .threads, .x])
        #expect(summary.postStatus(on: .bluesky) == .replyFailed("Too big"))
        #expect(summary.postStatus(on: .mastodon) == .notFinished)
        #expect(summary.postStatus(on: .x) == .marked(date))
        #expect(summary.postStatus(on: .threads) == .failed("No"))
        #expect(summary.postStatus(on: .facebook) == nil)
        #expect(summary.sitesNeedingAttention == [.bluesky, .mastodon, .threads])
        #expect(summary.isClipPosted(on: .bluesky))
        #expect(summary.hasDirectPost(on: .bluesky))
        #expect(!summary.hasDirectPost(on: .x))
        #expect(summary.postURL(on: .bluesky)?.absoluteString == "https://bsky.app/p/1")
    }

    /// #189: View Post opens only a web page, never a file or another app.
    @Test(arguments: [
        ("https://bsky.app/profile/a/post/1", true),
        ("http://example.com/p/1", true),
        (" https://x.com/a/status/1 ", true),
        ("file:///Applications/Calculator.app", false),
        ("javascript:alert(1)", false),
        ("customscheme://open", false),
        ("https://", false),
        ("x.com/a/status/1", false),
        ("", false),
    ])
    func viewPostOpensOnlyWebPages(address: String, opens: Bool) {
        #expect((Post.webURL(from: address) != nil) == opens)
        let post = Post(clipId: 1, platform: "x", status: .marked, url: address)
        #expect((post.webURL != nil) == opens)
    }

    @Test func anUnfinishedPostNeedsAttention() throws {
        let (db, id) = try library(posts: [
            Self.part1,
            Post(clipId: 0, platform: "bluesky", part: 2, status: .pending),
        ])
        let summary = try summary(db, id)
        #expect(summary.postState == .needsAttention)
        #expect(summary.postStatus(on: .bluesky) == .replyFailed("The app stopped before the reply went out."))
    }

    @Test func aCompleteThreadIsPosted() throws {
        var reply = Self.part1
        reply.part = 2
        let (db, id) = try library(posts: [Self.part1, reply])
        let summary = try summary(db, id)
        #expect(summary.postState == .posted(sites: 1))
        #expect(summary.postStatus(on: .bluesky) == .posted(Self.part1.postedAt))
        #expect(summary.sitesNeedingAttention.isEmpty)
    }

    // MARK: Retry

    @Test func retrySendsOnlyTheFailedReply() async throws {
        let (db, id) = try library(posts: [
            Self.part1,
            Post(clipId: 0, platform: "bluesky", part: 2, status: .failed, error: "Too big"),
        ])
        let accounts = FakeAccounts()
        let library = LibraryModel(database: db, posting: PostingCenter(database: db, accounts: accounts))
        let summary = try summary(db, id)
        #expect(library.retrySites(summary) == [.bluesky])

        await library.retry(summary, on: .bluesky, defaults: try defaults())
        #expect(library.errorMessage == nil)
        #expect(library.notice?.text == "“S” is posted to Bluesky.")
        #expect(await accounts.poster.clips.isEmpty, "The clip post did not go out again")
        #expect(await accounts.poster.replies.map { $0.ids["cid"] } == ["c1"], "The reply went under the clip post")
        #expect(try self.summary(db, id).postStatus(on: .bluesky) == .posted(Self.part1.postedAt))
        #expect(library.posting.working.isEmpty)
    }

    @Test func retryPostsTheClipWithTheSavedCaption() async throws {
        let (db, id) = try library(draft: ShareDraft(caption: "Saved caption", sites: [.bluesky], addLinks: true), posts: [
            Post(clipId: 0, platform: "bluesky", part: 1, status: .failed, error: "Offline"),
        ])
        let accounts = FakeAccounts()
        let library = LibraryModel(database: db, posting: PostingCenter(database: db, accounts: accounts))
        await library.retryAll(try summary(db, id))
        #expect(library.errorMessage == nil)
        #expect(await accounts.poster.clips.map(\.caption) == ["Saved caption"])
        #expect(try summary(db, id).posts(on: .bluesky).map(\.status) == [.posted, .posted])
    }

    @Test func withoutASavedCaptionTheClipPostStartsOnTheShareScreen() throws {
        let (db, id) = try library(draft: nil, posts: [
            Post(clipId: 0, platform: "bluesky", part: 1, status: .failed, error: "Offline"),
        ])
        let library = LibraryModel(database: db, posting: PostingCenter(database: db, accounts: FakeAccounts()))
        let summary = try summary(db, id)
        #expect(library.needsShareScreen(summary, on: .bluesky))
        #expect(library.retrySites(summary).isEmpty)
    }

    @Test func retryWithoutALoginShowsAnError() async throws {
        let (db, id) = try library(posts: [
            Post(clipId: 0, platform: "bluesky", part: 1, status: .failed, error: "Offline"),
        ])
        let accounts = FakeAccounts(names: [:])
        let library = LibraryModel(database: db, posting: PostingCenter(database: db, accounts: accounts))
        let summary = try summary(db, id)
        #expect(library.retrySites(summary).isEmpty)
        await library.retry(summary, on: .bluesky, defaults: try defaults())
        #expect(library.errorMessage == "Bluesky: The app is not logged in to Bluesky. Log in under Settings.")
        #expect(await accounts.poster.clips.isEmpty)
    }

    @Test func retryRefusesATextThatIsTooLong() async throws {
        let (db, id) = try library(draft: ShareDraft(caption: String(repeating: "a", count: 301), sites: [.bluesky]), posts: [
            Post(clipId: 0, platform: "bluesky", part: 1, status: .failed, error: "Offline"),
        ])
        let accounts = FakeAccounts()
        let library = LibraryModel(database: db, posting: PostingCenter(database: db, accounts: accounts))
        await library.retry(try summary(db, id), on: .bluesky, defaults: try defaults())
        #expect(library.errorMessage?.hasPrefix("The text is too long for Bluesky.") == true)
        #expect(await accounts.poster.clips.isEmpty)
    }

    // MARK: Delete

    @Test func deletePostRemovesTheThreadOnTheSiteAndInTheLibrary() async throws {
        var reply = Self.part1
        reply.part = 2
        reply.remoteId = #"{"cid":"c2","uri":"at://did:plc:test/app.bsky.feed.post/2"}"#
        let (db, id) = try library(posts: [Self.part1, reply])
        let accounts = FakeAccounts()
        let library = LibraryModel(database: db, posting: PostingCenter(database: db, accounts: accounts))
        await library.deletePosts(try summary(db, id), on: .bluesky)
        #expect(library.errorMessage == nil)
        #expect(await accounts.poster.deleted.map { $0.ids["cid"] } == ["c2", "c1"])
        #expect(try summary(db, id).posts.isEmpty)
    }

    @Test func removeFromHistoryKeepsThePostOnTheSite() async throws {
        let (db, id) = try library(posts: [
            Self.part1,
            Post(clipId: 0, platform: "x", part: 1, status: .marked),
        ])
        let accounts = FakeAccounts()
        let library = LibraryModel(database: db, posting: PostingCenter(database: db, accounts: accounts))
        library.removeHistory(try summary(db, id), on: .bluesky)
        #expect(await accounts.poster.deleted.isEmpty)
        #expect(try summary(db, id).postedSites == [.x])
    }

    // MARK: Shared center

    @Test func theShareScreenAndTheLibraryShareTheCenter() async throws {
        let (db, id) = try library()
        let accounts = FakeAccounts()
        let center = PostingCenter(database: db, accounts: accounts)
        let share = ShareModel(clipId: id, database: db, defaults: try defaults(), posting: center)
        let thread = try #require(ClipThread.make(summary: try summary(db, id), draft: share.draft))
        await accounts.poster.hold()
        let posting = Task { await share.post(on: .bluesky) }
        for _ in 0..<500 where center.step(clipId: id, site: .bluesky) != "Uploading the video…" {
            try await Task.sleep(for: .milliseconds(2))
        }
        #expect(center.step(clipId: id, site: .bluesky) == "Uploading the video…")
        #expect(center.isWorking(clipId: id))
        #expect(share.working == [.bluesky: "Uploading the video…"])

        // The Library cannot send the same post while the Share screen sends it.
        await #expect(throws: PostingCenter.Busy.self) {
            try await center.post(thread, clipId: id, on: .bluesky)
        }

        await accounts.poster.release()
        await posting.value
        #expect(share.errorMessage == nil)
        #expect(await accounts.poster.clips.count == 1)
        #expect(!center.isWorking(clipId: id))
        #expect(share.working.isEmpty)
    }
}
