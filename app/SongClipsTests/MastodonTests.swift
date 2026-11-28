import Foundation
import Testing
@testable import SongClips

/// Mastodon direct posting (issue #15). All requests go to `FakeHTTP`, and the login page is a
/// fake that answers at once.
@Suite("Mastodon")
struct MastodonTests {
    static let server = "social.example.test"

    static func loginReplies() -> [String: [FakeHTTP.Reply]] {
        [
            "/api/v1/apps": [(200, #"{"id":"1","name":"SongClips","client_id":"cid","client_secret":"csecret"}"#)],
            "/oauth/token": [(200, #"{"access_token":"tok-1","token_type":"Bearer","scope":"write:statuses"}"#)],
            "/api/v1/accounts/verify_credentials": [(200, #"{"id":"9","acct":"tester","username":"tester"}"#)],
            "/oauth/revoke": [(200, "{}")],
        ]
    }

    /// A login page that the person accepts. It sends back the state of the request.
    @MainActor static func accept(_ url: URL, _ scheme: String) async throws -> URL {
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let state = items.first { $0.name == "state" }?.value ?? ""
        return URL(string: "\(scheme)://oauth?code=the-code&state=\(state)")!
    }

    @Test func pkceChallengeIsTheHashOfTheVerifier() {
        // The expected value is from: printf '%s' songclips-test-verifier | openssl dgst -sha256 -binary | base64url
        let pkce = PKCE(verifier: "songclips-test-verifier")
        #expect(pkce.challenge == "MN_UtpqPdVxEALPq_DhnHrrhgculOR0H3qPtU0ibNXQ")
        #expect(PKCE().verifier.count >= 43)
    }

    @MainActor @Test func loginRegistersTheAppAndKeepsTheToken() async throws {
        let http = FakeHTTP(Self.loginReplies())
        let secrets = MemorySecrets()
        let name = "MastodonTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        var pages: [URL] = []

        let account = try await MastodonLogin.logIn(server: "https://Social.Example.Test/", api: MastodonAPI(http: http),
                                                    secrets: secrets, defaults: defaults) { url, scheme in
            pages.append(url)
            return try await Self.accept(url, scheme)
        }
        #expect(account == "@tester@social.example.test")
        #expect(MastodonLogin.accountName(in: defaults) == "@tester@social.example.test")
        #expect(defaults.string(forKey: MastodonServer.key) == Self.server)
        #expect(try secrets.secret(for: MastodonLogin.tokenAccount) == "tok-1")

        let register = try #require(http.requests(to: "/api/v1/apps").first?.jsonBody)
        #expect(register["redirect_uris"] as? String == "songclips://oauth")
        #expect(register["scopes"] as? String == "write:statuses write:media read:accounts")

        let page = try #require(pages.first)
        #expect(page.host() == Self.server)
        #expect(page.path() == "/oauth/authorize")
        let query = URLComponents(url: page, resolvingAgainstBaseURL: false)?.queryItems ?? []
        #expect(query.first { $0.name == "client_id" }?.value == "cid")
        #expect(query.first { $0.name == "code_challenge_method" }?.value == "S256")

        let token = try #require(http.requests(to: "/oauth/token").first?.jsonBody)
        #expect(token["code"] as? String == "the-code")
        #expect(token["client_secret"] as? String == "csecret")
        let challenge = query.first { $0.name == "code_challenge" }?.value
        #expect(PKCE(verifier: token["code_verifier"] as? String).challenge == challenge)

        // A second login on the same server uses the saved registration.
        _ = try await MastodonLogin.logIn(server: Self.server, api: MastodonAPI(http: http), secrets: secrets,
                                          defaults: defaults, authenticate: Self.accept)
        #expect(http.requests(to: "/api/v1/apps").count == 1)

        let accounts = AppAccounts(defaults: defaults, secrets: secrets, http: http)
        #expect(accounts.accountName(for: .mastodon) == "@tester@social.example.test")
        #expect(try accounts.poster(for: .mastodon).site == .mastodon)

        try await MastodonLogin.logOut(api: MastodonAPI(http: http), secrets: secrets, defaults: defaults)
        #expect(http.requests(to: "/oauth/revoke").first?.jsonBody?["token"] as? String == "tok-1")
        #expect(MastodonLogin.accountName(in: defaults) == nil)
        #expect(try secrets.secret(for: MastodonLogin.tokenAccount) == nil)
        #expect(accounts.accountName(for: .mastodon) == nil)
    }

    @MainActor @Test func aLoginPageWithTheWrongStateIsRefused() async throws {
        let http = FakeHTTP(Self.loginReplies())
        let secrets = MemorySecrets()
        let name = "MastodonTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }

        await #expect(throws: MastodonLogin.LoginFailed.self) {
            try await MastodonLogin.logIn(server: Self.server, api: MastodonAPI(http: http), secrets: secrets,
                                          defaults: defaults) { _, _ in URL(string: "songclips://oauth?code=x&state=other")! }
        }
        await #expect(throws: MastodonLogin.LoginFailed.self) {
            try await MastodonLogin.logIn(server: Self.server, api: MastodonAPI(http: http), secrets: secrets,
                                          defaults: defaults) { _, _ in URL(string: "songclips://oauth?error=access_denied")! }
        }
        await #expect(throws: MastodonLogin.BadServer.self) {
            try await MastodonLogin.logIn(server: "not a server", api: MastodonAPI(http: http), secrets: secrets,
                                          defaults: defaults, authenticate: Self.accept)
        }
        #expect(http.requests(to: "/oauth/token").isEmpty)
        #expect(try secrets.secret(for: MastodonLogin.tokenAccount) == nil)
        #expect(MastodonLogin.accountName(in: defaults) == nil)
    }

    // MARK: Thread

    static func postReplies() -> [String: [FakeHTTP.Reply]] {
        [
            "/api/v2/media": [(202, #"{"id":"m1","url":null}"#), (200, #"{"id":"m2","url":"https://files.example.test/m2.jpg"}"#)],
            "/api/v1/media/m1": [
                (206, #"{"id":"m1","url":null}"#),
                (200, #"{"id":"m1","url":"https://files.example.test/m1.mp4"}"#),
            ],
            "/api/v1/statuses": [
                (200, #"{"id":"111","url":"https://social.example.test/@tester/111"}"#),
                (200, #"{"id":"112","url":"https://social.example.test/@tester/112"}"#),
            ],
            "/api/v1/statuses/111": [(200, "{}")],
            "/api/v1/statuses/112": [(404, #"{"error":"Record not found"}"#)],
        ]
    }

    @Test func postsTheClipThenAnUnlistedReply() async throws {
        let folder = try BlueskyTests.temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let thread = try BlueskyTests.thread(in: folder)
        let http = FakeHTTP(Self.postReplies())
        let poster = MastodonPoster(api: MastodonAPI(http: http, pollInterval: .milliseconds(1)),
                                    server: Self.server, token: "tok-1", language: "en")

        let first = try await poster.postClip(thread) { _ in }
        #expect(first == RemotePost(url: "https://social.example.test/@tester/111", ids: ["id": "111"]))
        let second = try await poster.postReply(thread, to: first) { _ in }
        #expect(second.ids == ["id": "112"])

        // The video waits until the server has processed it.
        #expect(http.requests(to: "/api/v1/media/m1").count == 2)
        let upload = try #require(http.requests(to: "/api/v2/media").first)
        #expect(upload.value(forHTTPHeaderField: "Authorization") == "Bearer tok-1")
        #expect(upload.value(forHTTPHeaderField: "Content-Type")?.hasPrefix("multipart/form-data; boundary=") == true)
        let form = String(decoding: upload.httpBody ?? Data(), as: UTF8.self)
        #expect(form.contains(#"name="file"; filename="clip.mp4""#))
        #expect(form.contains("Content-Type: video/mp4"))
        #expect(form.contains("Audio clip of \"S\" by A, shown over the album art."))
        #expect(form.hasSuffix("--\r\n"))

        let statuses = http.requests(to: "/api/v1/statuses")
        #expect(statuses.allSatisfy { $0.value(forHTTPHeaderField: "Idempotency-Key") != nil })
        let post1 = try #require(statuses.first?.jsonBody)
        #expect(post1["status"] as? String == "Love this #NowPlaying")
        #expect(post1["media_ids"] as? [String] == ["m1"])
        #expect(post1["visibility"] as? String == "public")
        #expect(post1["in_reply_to_id"] == nil)
        let post2 = try #require(statuses.last?.jsonBody)
        #expect(post2["status"] as? String == "🎵 A — S\n\nSpotify: https://open.spotify.com/track/1")
        #expect(post2["media_ids"] as? [String] == ["m2"])
        #expect(post2["visibility"] as? String == "unlisted")
        #expect(post2["in_reply_to_id"] as? String == "111")
    }

    @Test func deleteSendsDeleteAndAcceptsAMissingPost() async throws {
        let http = FakeHTTP(Self.postReplies())
        let poster = MastodonPoster(api: MastodonAPI(http: http), server: Self.server, token: "tok-1")
        try await poster.delete(RemotePost(url: nil, ids: ["id": "112"]))
        try await poster.delete(RemotePost(url: nil, ids: ["id": "111"]))
        #expect(http.requests.map(\.httpMethod) == ["DELETE", "DELETE"])
        #expect(http.requests.last?.url?.path() == "/api/v1/statuses/111")
    }

    @MainActor @Test func shareScreenPostsToBothSites() async throws {
        let db = try AppDatabase.inMemory()
        let song = try db.saveSong(Song(artist: "A", title: "S"))
        let saved = try db.insertClip(Clip(songId: song.id!, startSeconds: 0, lengthSeconds: 30, caption: "🎵 A — S\n\nSpotify: https://s/1"),
                                      renders: [Render(clipId: 0, kind: .video, path: "clips/X/a.mp4")])
        let id = saved.clip.id!
        let accounts = FakeAccounts(names: [.bluesky: "@tester.bsky.social", .mastodon: "@tester@social.example.test"])
        let name = "MastodonTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let model = ShareModel(clipId: id, database: db, defaults: defaults, accounts: accounts)
        model.draft = ShareDraft(caption: "Hi", sites: [.bluesky, .mastodon], addLinks: true)

        #expect(model.directSites == [.bluesky, .mastodon])
        #expect(model.replyText(on: .mastodon) == "🎵 A — S\n\nSpotify: https://s/1")
        #expect(model.count(on: .mastodon) == 2)
        #expect(model.plan == "Posts to Bluesky and Mastodon: the clip, then a reply with the links.")

        await model.postSelected()
        #expect(model.errorMessage == nil)
        #expect(await accounts.posters[.bluesky]?.clips.count == 1)
        #expect(await accounts.posters[.mastodon]?.clips.count == 1)
        #expect(model.summary?.posts(on: .bluesky).map(\.status) == [.posted, .posted])
        #expect(model.summary?.posts(on: .mastodon).map(\.status) == [.posted, .posted])
        #expect(model.sitesToPost.isEmpty)
        #expect(model.plan == "The clip is posted on all checked sites.")
    }
}
