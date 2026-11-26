import Foundation
@testable import SongClips

// Fakes for the direct posting tests. No test sends a request to a real site or posts to a
// real account.

/// An HTTP client that answers from a table of replies, by URL path, and keeps each request.
final class FakeHTTP: HTTPClient, @unchecked Sendable {
    typealias Reply = (status: Int, body: String)

    private let lock = NSLock()
    private var log: [URLRequest] = []
    private var replies: [String: [Reply]]

    /// `replies` maps a URL path to the replies, in order. The last reply repeats. A key can also
    /// be the host and the path, for example "api.deezer.com/search", when two hosts use the same path.
    init(_ replies: [String: [Reply]]) {
        self.replies = replies
    }

    /// Replies with a binary body, for example an image, by URL path. They come before `replies`.
    var dataReplies: [String: Data] = [:]

    var requests: [URLRequest] { lock.withLock { log } }

    func requests(to path: String) -> [URLRequest] { requests.filter { Self.keys(for: $0).contains(path) } }

    /// The host and path first, then the path alone.
    private static func keys(for request: URLRequest) -> [String] {
        let path = request.url?.path() ?? ""
        return [(request.url?.host() ?? "") + path, path]
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        if let path = Self.keys(for: request).first(where: { dataReplies[$0] != nil }) {
            lock.withLock { log.append(request) }
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (dataReplies[path]!, response)
        }
        let reply: Reply = lock.withLock {
            log.append(request)
            guard let path = Self.keys(for: request).first(where: { replies[$0] != nil }),
                  var list = replies[path], !list.isEmpty else { return (404, #"{"error":"NotFound","message":"No fake reply"}"#) }
            let next = list.count > 1 ? list.removeFirst() : list[0]
            replies[path] = list
            return next
        }
        let response = HTTPURLResponse(url: request.url!, statusCode: reply.status, httpVersion: nil, headerFields: nil)!
        return (Data(reply.body.utf8), response)
    }
}

extension URLRequest {
    /// The JSON body as a dictionary.
    var jsonBody: [String: Any]? {
        httpBody.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
    }
}

/// Secrets in memory, in place of the Keychain.
final class MemorySecrets: SecretStore, @unchecked Sendable {
    private let lock = NSLock()
    private var values: [String: String] = [:]

    func secret(for account: String) throws -> String? { lock.withLock { values[account] } }
    func setSecret(_ value: String, for account: String) throws { lock.withLock { values[account] = value } }
    func deleteSecret(for account: String) throws { _ = lock.withLock { values.removeValue(forKey: account) } }
}

/// A poster that keeps what it was asked to post.
actor FakePoster: SitePoster {
    nonisolated let site: SocialSite
    private(set) var clips: [ClipThread] = []
    private(set) var replies: [RemotePost] = []
    private(set) var deleted: [RemotePost] = []
    var clipError: Error?
    var replyError: Error?
    /// When true, a clip post waits after its first step until `release()`.
    private var holds = false
    private var waiting: [CheckedContinuation<Void, Never>] = []

    init(site: SocialSite = .bluesky) {
        self.site = site
    }

    func fail(clip: Error? = nil, reply: Error? = nil) {
        clipError = clip
        replyError = reply
    }

    func hold() { holds = true }

    func release() {
        holds = false
        waiting.forEach { $0.resume() }
        waiting = []
    }

    func postClip(_ thread: ClipThread, progress: @escaping @MainActor @Sendable (String) -> Void) async throws -> RemotePost {
        await progress("Uploading the video…")
        if holds { await withCheckedContinuation { waiting.append($0) } }
        if let clipError { throw clipError }
        clips.append(thread)
        return RemotePost(url: "https://example.test/post/1", ids: ["uri": "at://did:plc:test/app.bsky.feed.post/1", "cid": "c1"])
    }

    func postReply(_ thread: ClipThread, to parent: RemotePost,
                   progress: @escaping @MainActor @Sendable (String) -> Void) async throws -> RemotePost {
        if let replyError { throw replyError }
        replies.append(parent)
        return RemotePost(url: "https://example.test/post/2", ids: ["uri": "at://did:plc:test/app.bsky.feed.post/2", "cid": "c2"])
    }

    func delete(_ post: RemotePost) async throws {
        deleted.append(post)
    }
}

/// Accounts with fixed names and one fake poster for each site.
@MainActor final class FakeAccounts: PostingAccounts {
    var names: [SocialSite: String]
    private(set) var posters: [SocialSite: FakePoster] = [:]
    /// The Bluesky poster.
    var poster: FakePoster { posters[.bluesky]! }

    init(names: [SocialSite: String] = [.bluesky: "@tester.bsky.social"]) {
        self.names = names
        for site in SocialSite.allCases { posters[site] = FakePoster(site: site) }
    }

    func accountName(for site: SocialSite) -> String? { names[site] }

    func poster(for site: SocialSite) throws -> any SitePoster {
        guard names[site] != nil, let poster = posters[site] else { throw NotLoggedIn(site: site) }
        return poster
    }
}

struct FakeError: LocalizedError {
    var errorDescription: String? { "The fake site refused the post." }
}
