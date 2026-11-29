import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import SongClips

/// Bluesky direct posting (issue #14). All requests go to `FakeHTTP`.
@Suite("Bluesky")
struct BlueskyTests {
    // MARK: Login

    @MainActor @Test func logInSaysWhatIsMissing() {
        let note = "Enter a handle and an app password."
        #expect(BlueskyAccountSection.missingFieldsNote(identifier: "", password: "") == note)
        #expect(BlueskyAccountSection.missingFieldsNote(identifier: " ", password: "abcd-efgh") == note)
        #expect(BlueskyAccountSection.missingFieldsNote(identifier: "me.bsky.social", password: "") == note)
        #expect(BlueskyAccountSection.missingFieldsNote(identifier: "me.bsky.social", password: "abcd-efgh") == nil)
    }

    @Test func identifierGetsTheDefaultDomain() {
        #expect(BlueskyAPI.identifier("@Tester") == "tester.bsky.social")
        #expect(BlueskyAPI.identifier(" tester.example.com ") == "tester.example.com")
        #expect(BlueskyAPI.identifier("did:plc:AbC") == "did:plc:AbC")
    }

    @Test func appPasswordForm() {
        #expect(BlueskyAPI.isAppPassword("abcd-efgh-ijkl-mnop"))
        #expect(BlueskyAPI.isAppPassword(" ab12-CD34-ef56-gh78 "))
        #expect(!BlueskyAPI.isAppPassword("my real password"))
        #expect(!BlueskyAPI.isAppPassword("abcd-efgh-ijkl"))
    }

    static let session = #"""
    {"did":"did:plc:test","handle":"tester.bsky.social","accessJwt":"jwt-1","refreshJwt":"r",
     "didDoc":{"service":[{"id":"#atproto_pds","type":"AtprotoPersonalDataServer","serviceEndpoint":"https://pds.example.test/"}]}}
    """#

    @Test func sessionUsesThePDSOfTheAccount() async throws {
        let http = FakeHTTP(["/xrpc/com.atproto.server.createSession": [(200, Self.session)]])
        let api = BlueskyAPI(http: http, entryway: URL(string: "https://entry.example.test")!)
        let session = try await api.createSession(identifier: "tester", password: "abcd-efgh-ijkl-mnop")
        #expect(session.did == "did:plc:test")
        #expect(session.pds == URL(string: "https://pds.example.test"))
        let body = try #require(http.requests.first?.jsonBody)
        #expect(body["identifier"] as? String == "tester.bsky.social")
        #expect(http.requests.first?.url?.host() == "entry.example.test")
    }

    /// #193: the access token goes to the server in the DID document, so the app uses it only
    /// when it is https. Else the session uses the entryway.
    @Test func aServerWithoutHTTPSIsNotUsed() async throws {
        let plain = Self.session.replacingOccurrences(of: "https://pds.example.test/", with: "http://pds.example.test/")
        let http = FakeHTTP(["/xrpc/com.atproto.server.createSession": [(200, plain)]])
        let api = BlueskyAPI(http: http, entryway: URL(string: "https://entry.example.test")!)
        let session = try await api.createSession(identifier: "tester", password: "abcd-efgh-ijkl-mnop")
        #expect(session.pds == URL(string: "https://entry.example.test"))
    }

    @Test(arguments: [
        ("https://pds.example.test/", "https://pds.example.test"), ("HTTPS://pds.example.test", "HTTPS://pds.example.test"),
        ("https://pds.example.test:8443", "https://pds.example.test:8443"),
        ("http://pds.example.test", nil), ("ws://pds.example.test", nil), ("file:///etc", nil),
        ("https://", nil), ("pds.example.test", nil), ("https://user:pw@pds.example.test", nil), ("", nil),
    ] as [(String, String?)])
    func serverAddressesMustBeHTTPS(text: String, expected: String?) {
        #expect(BlueskyAPI.serverURL(text)?.absoluteString == expected)
    }

    @MainActor @Test func loginKeepsTheAppPasswordInTheSecretStore() async throws {
        let http = FakeHTTP(["/xrpc/com.atproto.server.createSession": [(200, Self.session)]])
        let secrets = MemorySecrets()
        let name = "BlueskyTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }

        await #expect(throws: BlueskyLogin.NotAppPassword.self) {
            try await BlueskyLogin.logIn(identifier: "tester", password: "account password",
                                         api: BlueskyAPI(http: http), secrets: secrets, defaults: defaults)
        }
        #expect(http.requests.isEmpty, "A password that is not an app password does not go to Bluesky")

        let handle = try await BlueskyLogin.logIn(identifier: "tester", password: "abcd-efgh-ijkl-mnop",
                                                  api: BlueskyAPI(http: http), secrets: secrets, defaults: defaults)
        #expect(handle == "tester.bsky.social")
        #expect(BlueskyLogin.handle(in: defaults) == "tester.bsky.social")
        #expect(try secrets.secret(for: BlueskyLogin.passwordAccount) == "abcd-efgh-ijkl-mnop")
        #expect(defaults.string(forKey: BlueskyLogin.passwordAccount) == nil, "The password is not in UserDefaults")

        let accounts = AppAccounts(defaults: defaults, secrets: secrets, http: http)
        #expect(accounts.accountName(for: .bluesky) == "@tester.bsky.social")
        #expect(accounts.accountName(for: .mastodon) == nil)
        #expect(try accounts.poster(for: .bluesky).site == .bluesky)

        try BlueskyLogin.logOut(secrets: secrets, defaults: defaults)
        #expect(accounts.accountName(for: .bluesky) == nil)
        #expect(try secrets.secret(for: BlueskyLogin.passwordAccount) == nil)
        #expect(throws: NotLoggedIn.self) { try accounts.poster(for: .bluesky) }
    }

    @Test func badLoginShowsTheMessageOfBluesky() async throws {
        let http = FakeHTTP(["/xrpc/com.atproto.server.createSession": [
            (401, #"{"error":"AuthenticationRequired","message":"Invalid identifier or password"}"#),
        ]])
        do {
            _ = try await BlueskyAPI(http: http).createSession(identifier: "tester", password: "abcd-efgh-ijkl-mnop")
            Issue.record("The login did not fail")
        } catch let error as HTTPError {
            #expect(error.status == 401)
            #expect(error.localizedDescription == "bsky.social: Invalid identifier or password (HTTP 401)")
        }
    }

    // MARK: Rich text

    @Test func linksAndTagsGetFacetsWithByteOffsets() {
        let text = "🎵 Hi #NowPlaying https://example.test/a."
        let rich = BlueskyText.detected(text)
        let bytes = Array(text.utf8)
        func slice(_ facet: BlueskyFacet) -> String {
            String(decoding: bytes[facet.index.byteStart..<facet.index.byteEnd], as: UTF8.self)
        }
        #expect(rich.facets.count == 2)
        #expect(slice(rich.facets[0]) == "#NowPlaying")
        #expect(rich.facets[0].features == [.tag("NowPlaying")])
        // The full stop after the link is not part of the link.
        #expect(slice(rich.facets[1]) == "https://example.test/a")
        #expect(rich.facets[1].features == [.link("https://example.test/a")])
        #expect(BlueskyText.detected("a #123 b").facets.isEmpty)
    }

    @Test func linksReplyShowsShortLabels() {
        let post = "🎵 Radiohead — Weird Fishes\n\nSpotify: https://open.spotify.com/track/1\n"
            + "Apple Music: https://music.apple.com/x?i=2\nhttps://song.link/i/3\nThanks #NowPlaying\n"
        let rich = BlueskyText.linksReply(post)
        #expect(rich.text == "🎵 Radiohead — Weird Fishes\n\nListen: Spotify · Apple Music · song.link\nThanks #NowPlaying")
        let bytes = Array(rich.text.utf8)
        let labels = rich.facets.map { String(decoding: bytes[$0.index.byteStart..<$0.index.byteEnd], as: UTF8.self) }
        #expect(labels == ["Spotify", "Apple Music", "song.link", "#NowPlaying"])
        #expect(rich.facets[1].features == [.link("https://music.apple.com/x?i=2")])
        #expect(rich.text.count <= 300)
    }

    // MARK: Records

    @Test func postRecordHasTheBlueskyFieldNames() throws {
        let blob = BlueskyBlob(ref: .init(link: "bafy"), mimeType: "video/mp4", size: 10)
        let record = BlueskyPostRecord(text: .detected("Hi"), createdAt: Date(timeIntervalSince1970: 0), langs: ["en"],
                                       embed: .video(blob, alt: "Alt", size: PixelSize(width: 1080, height: 1920)))
        let json = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(record)) as? [String: Any])
        #expect(json["$type"] as? String == "app.bsky.feed.post")
        #expect(json["createdAt"] as? String == "1970-01-01T00:00:00.000Z")
        #expect(json["facets"] == nil, "No empty facets")
        #expect(json["reply"] == nil)
        let embed = try #require(json["embed"] as? [String: Any])
        #expect(embed["$type"] as? String == "app.bsky.embed.video")
        #expect((embed["video"] as? [String: Any])?["$type"] as? String == "blob")
        #expect(((embed["video"] as? [String: Any])?["ref"] as? [String: Any])?["$link"] as? String == "bafy")
        #expect((embed["aspectRatio"] as? [String: Any])?["height"] as? Int == 1920)
    }

    // MARK: Thread

    static let videoBlob = #"{"$type":"blob","ref":{"$link":"bafy-video"},"mimeType":"video/mp4","size":5}"#
    static let imageBlob = #"{"$type":"blob","ref":{"$link":"bafy-image"},"mimeType":"image/jpeg","size":9}"#

    static func blueskyReplies(upload: [FakeHTTP.Reply]? = nil) -> [String: [FakeHTTP.Reply]] {
        [
            "/xrpc/com.atproto.server.createSession": [(200, session)],
            "/xrpc/com.atproto.server.getServiceAuth": [(200, #"{"token":"svc-token"}"#)],
            "/xrpc/app.bsky.video.uploadVideo": upload ?? [(200, #"{"jobStatus":{"jobId":"job-1","state":"JOB_STATE_CREATED"}}"#)],
            "/xrpc/app.bsky.video.getJobStatus": [
                (200, #"{"jobStatus":{"jobId":"job-1","state":"JOB_STATE_ENCODING","progress":50}}"#),
                (200, #"{"jobStatus":{"jobId":"job-1","state":"JOB_STATE_COMPLETED","blob":\#(videoBlob)}}"#),
            ],
            "/xrpc/com.atproto.repo.uploadBlob": [(200, #"{"blob":\#(imageBlob)}"#)],
            "/xrpc/com.atproto.repo.createRecord": [
                (200, #"{"uri":"at://did:plc:test/app.bsky.feed.post/3aaa","cid":"cid-1"}"#),
                (200, #"{"uri":"at://did:plc:test/app.bsky.feed.post/3bbb","cid":"cid-2"}"#),
            ],
            "/xrpc/com.atproto.repo.deleteRecord": [(200, "{}")],
        ]
    }

    /// A thread with a small video file and a cover image in a temporary folder.
    static func thread(in folder: URL) throws -> ClipThread {
        let video = folder.appending(path: "clip.mp4")
        try Data("not a real video".utf8).write(to: video)
        let cover = folder.appending(path: "cover.jpg")
        try #require(TestImages.jpeg(width: 600, height: 600)).write(to: cover)
        return ClipThread(caption: "Love this #NowPlaying", video: video, videoSize: PixelSize(width: 1080, height: 1920),
                          reply: "🎵 A — S\n\nSpotify: https://open.spotify.com/track/1", cover: cover,
                          artist: "A", title: "S")
    }

    static func temporaryFolder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appending(path: "BlueskyTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    @Test func postsTheClipThenTheReply() async throws {
        let folder = try Self.temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let thread = try Self.thread(in: folder)
        let http = FakeHTTP(Self.blueskyReplies())
        let api = BlueskyAPI(http: http, pollInterval: .milliseconds(1))
        let poster = BlueskyPoster(api: api, identifier: "tester", password: "abcd-efgh-ijkl-mnop", language: "en")
        let steps = StepLog()

        let first = try await poster.postClip(thread) { steps.add($0) }
        #expect(first.url == "https://bsky.app/profile/tester.bsky.social/post/3aaa")
        #expect(first.ids == ["uri": "at://did:plc:test/app.bsky.feed.post/3aaa", "cid": "cid-1"])
        let second = try await poster.postReply(thread, to: first) { steps.add($0) }
        #expect(second.url == "https://bsky.app/profile/tester.bsky.social/post/3bbb")

        // One login for both posts.
        #expect(http.requests(to: "/xrpc/com.atproto.server.createSession").count == 1)
        #expect(await steps.items.contains("Bluesky is processing the video… 50%"))

        // The video goes to the video service with the token for the PDS.
        let auth = try #require(http.requests(to: "/xrpc/com.atproto.server.getServiceAuth").first)
        #expect(auth.url?.host() == "pds.example.test")
        #expect(auth.url?.query()?.contains("aud=did:web:pds.example.test") == true)
        #expect(auth.value(forHTTPHeaderField: "Authorization") == "Bearer jwt-1")
        let upload = try #require(http.requests(to: "/xrpc/app.bsky.video.uploadVideo").first)
        #expect(upload.url?.host() == "video.bsky.app")
        #expect(upload.value(forHTTPHeaderField: "Authorization") == "Bearer svc-token")
        #expect(upload.httpBody == Data("not a real video".utf8))

        let records = http.requests(to: "/xrpc/com.atproto.repo.createRecord").compactMap(\.jsonBody)
        #expect(records.count == 2)
        let post1 = try #require(records[0]["record"] as? [String: Any])
        #expect(records[0]["repo"] as? String == "did:plc:test")
        #expect(post1["text"] as? String == "Love this #NowPlaying")
        #expect((post1["facets"] as? [Any])?.count == 1)
        let embed1 = try #require(post1["embed"] as? [String: Any])
        #expect(embed1["alt"] as? String == "Audio clip of \"S\" by A, shown over the album art.")
        #expect(((embed1["video"] as? [String: Any])?["ref"] as? [String: Any])?["$link"] as? String == "bafy-video")

        let post2 = try #require(records[1]["record"] as? [String: Any])
        #expect(post2["text"] as? String == "🎵 A — S\n\nListen: Spotify")
        let reply = try #require(post2["reply"] as? [String: Any])
        #expect((reply["root"] as? [String: Any])?["cid"] as? String == "cid-1")
        #expect((reply["parent"] as? [String: Any])?["uri"] as? String == "at://did:plc:test/app.bsky.feed.post/3aaa")
        let images = try #require((post2["embed"] as? [String: Any])?["images"] as? [[String: Any]])
        #expect((images.first?["aspectRatio"] as? [String: Any])?["width"] as? Int == 600)
        let imageUpload = try #require(http.requests(to: "/xrpc/com.atproto.repo.uploadBlob").first)
        #expect(imageUpload.value(forHTTPHeaderField: "Content-Type") == "image/jpeg")
    }

    @Test func aVideoThatIsUploadedAlreadyIsUsed() async throws {
        let folder = try Self.temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let http = FakeHTTP(Self.blueskyReplies(upload: [(409, #"{"jobId":"job-1","error":"already_exists"}"#)]))
        let poster = BlueskyPoster(api: BlueskyAPI(http: http, pollInterval: .milliseconds(1)),
                                   identifier: "tester", password: "abcd-efgh-ijkl-mnop")
        _ = try await poster.postClip(try Self.thread(in: folder)) { _ in }
        #expect(http.requests(to: "/xrpc/app.bsky.video.getJobStatus").count == 2)
        #expect(http.requests(to: "/xrpc/com.atproto.repo.uploadBlob").isEmpty)
    }

    @Test func aFailedVideoServiceFallsBackToAPlainUpload() async throws {
        let folder = try Self.temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        var replies = Self.blueskyReplies()
        replies["/xrpc/app.bsky.video.getJobStatus"] = [(200, #"{"jobId":"job-1","state":"JOB_STATE_FAILED","error":"too long"}"#)]
        replies["/xrpc/com.atproto.repo.uploadBlob"] = [(200, #"{"blob":\#(Self.videoBlob)}"#)]
        let http = FakeHTTP(replies)
        let poster = BlueskyPoster(api: BlueskyAPI(http: http, pollInterval: .milliseconds(1)),
                                   identifier: "tester", password: "abcd-efgh-ijkl-mnop")
        _ = try await poster.postClip(try Self.thread(in: folder)) { _ in }
        let blob = try #require(http.requests(to: "/xrpc/com.atproto.repo.uploadBlob").first)
        #expect(blob.value(forHTTPHeaderField: "Content-Type") == "video/mp4")
        #expect(http.requests(to: "/xrpc/com.atproto.repo.createRecord").count == 1)
    }

    @Test func deleteUsesTheKeyOfThePost() async throws {
        let http = FakeHTTP(Self.blueskyReplies())
        let poster = BlueskyPoster(api: BlueskyAPI(http: http), identifier: "tester", password: "abcd-efgh-ijkl-mnop")
        try await poster.delete(RemotePost(url: nil, ids: ["uri": "at://did:plc:test/app.bsky.feed.post/3aaa", "cid": "c"]))
        let body = try #require(http.requests(to: "/xrpc/com.atproto.repo.deleteRecord").first?.jsonBody)
        #expect(body["repo"] as? String == "did:plc:test")
        #expect(body["collection"] as? String == "app.bsky.feed.post")
        #expect(body["rkey"] as? String == "3aaa")

        await #expect(throws: BlueskyAPI.OtherAccount.self) {
            try await poster.delete(RemotePost(url: nil, ids: ["uri": "at://did:plc:other/app.bsky.feed.post/1"]))
        }
    }

    // MARK: Images

    @Test func largeImagesAreMadeSmaller() throws {
        let big = try #require(TestImages.jpeg(width: 2400, height: 2400, noise: true))
        #expect(big.count > BlueskyPoster.maxImageBytes)
        let small = try #require(MediaInfo.jpeg(big, maxBytes: BlueskyPoster.maxImageBytes))
        #expect(small.count <= BlueskyPoster.maxImageBytes)
        let size = try #require(MediaInfo.imageSize(small))
        #expect(size.width == size.height)
        #expect(size.width <= 1400)
        let tiny = try #require(TestImages.jpeg(width: 10, height: 20))
        #expect(MediaInfo.jpeg(tiny, maxBytes: 1_000_000) == tiny)
        #expect(MediaInfo.imageSize(tiny) == PixelSize(width: 10, height: 20))
    }
}

/// The progress steps that a poster reported.
@MainActor final class StepLog {
    private(set) var items: [String] = []
    func add(_ step: String) { items.append(step) }
}

enum TestImages {
    /// A JPEG image. With `noise`, the image does not compress well, so the file is large.
    static func jpeg(width: Int, height: Int, noise: Bool = false) -> Data? {
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        if noise, let pixels = context.data?.assumingMemoryBound(to: UInt32.self) {
            var seed: UInt32 = 12345
            for index in 0..<(context.bytesPerRow / 4 * height) {
                seed = seed &* 1_664_525 &+ 1_013_904_223
                pixels[index] = seed
            }
        } else {
            context.setFillColor(CGColor(red: 0.2, green: 0.4, blue: 0.8, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        }
        guard let image = context.makeImage() else { return nil }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.95] as CFDictionary)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }
}
