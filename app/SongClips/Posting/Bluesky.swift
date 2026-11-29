import Foundation

// Direct posting to Bluesky (issue #14), ported from songpost.py.
// The login is the handle and an app password. OAuth can come later.

/// A logged-in Bluesky account.
struct BlueskySession: Equatable, Sendable {
    var did: String
    var handle: String
    var accessJwt: String
    /// The server that keeps the account data (PDS). Uploads and posts go there.
    var pds: URL
}

/// A file on the Bluesky server, as the server describes it. Posts refer to it.
struct BlueskyBlob: Codable, Equatable, Sendable {
    struct Link: Codable, Equatable, Sendable {
        var link: String
        enum CodingKeys: String, CodingKey { case link = "$link" }
    }

    var type = "blob"
    var ref: Link
    var mimeType: String
    var size: Int

    enum CodingKeys: String, CodingKey {
        case type = "$type"
        case ref, mimeType, size
    }
}

/// One `app.bsky.feed.post` record.
struct BlueskyPostRecord: Encodable, Equatable, Sendable {
    struct StrongRef: Codable, Equatable, Sendable {
        var uri: String
        var cid: String
    }

    struct ReplyRef: Encodable, Equatable, Sendable {
        var root: StrongRef
        var parent: StrongRef
    }

    struct Image: Encodable, Equatable, Sendable {
        var image: BlueskyBlob
        var alt: String
        var aspectRatio: PixelSize?
    }

    /// A video (`app.bsky.embed.video`) or images (`app.bsky.embed.images`).
    struct Embed: Encodable, Equatable, Sendable {
        var type: String
        var video: BlueskyBlob?
        var alt: String?
        var aspectRatio: PixelSize?
        var images: [Image]?

        static func video(_ blob: BlueskyBlob, alt: String, size: PixelSize?) -> Embed {
            Embed(type: "app.bsky.embed.video", video: blob, alt: alt, aspectRatio: size)
        }

        static func image(_ blob: BlueskyBlob, alt: String, size: PixelSize?) -> Embed {
            Embed(type: "app.bsky.embed.images", images: [Image(image: blob, alt: alt, aspectRatio: size)])
        }

        enum CodingKeys: String, CodingKey {
            case type = "$type"
            case video, alt, aspectRatio, images
        }
    }

    var type = "app.bsky.feed.post"
    var text: String
    var facets: [BlueskyFacet]?
    var createdAt: String
    var langs: [String]
    var reply: ReplyRef?
    var embed: Embed?

    init(text: BlueskyText, createdAt: Date, langs: [String], reply: ReplyRef? = nil, embed: Embed? = nil) {
        self.text = text.text
        facets = text.facets.isEmpty ? nil : text.facets
        self.createdAt = createdAt.formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true))
        self.langs = langs
        self.reply = reply
        self.embed = embed
    }

    enum CodingKeys: String, CodingKey {
        case type = "$type"
        case text, facets, createdAt, langs, reply, embed
    }
}

/// The Bluesky HTTP API (XRPC) calls that the app uses.
struct BlueskyAPI: Sendable {
    var http: any HTTPClient
    /// The login server for accounts on Bluesky's own servers.
    var entryway = URL(string: "https://bsky.social")!
    /// The service that makes uploaded videos ready to play.
    var videoService = URL(string: "https://video.bsky.app")!
    var pollInterval: Duration = .seconds(3)
    /// 200 checks at 3 seconds: 10 minutes.
    var maxPolls = 200

    /// "@name" → "name.bsky.social". A full handle or a DID stays as it is.
    static func identifier(_ text: String) -> String {
        var name = text.trimmingCharacters(in: .whitespacesAndNewlines)
        while name.hasPrefix("@") { name.removeFirst() }
        if !name.contains("."), !name.hasPrefix("did:"), !name.isEmpty { name += ".bsky.social" }
        return name.lowercased().hasPrefix("did:") ? name : name.lowercased()
    }

    /// True for the form of a Bluesky app password: four groups of four letters or digits.
    static func isAppPassword(_ text: String) -> Bool {
        text.trimmingCharacters(in: .whitespaces).wholeMatch(of: #/[a-zA-Z0-9]{4}(-[a-zA-Z0-9]{4}){3}/#) != nil
    }

    private func xrpc(_ base: URL, _ method: String) -> URL { base.appending(path: "xrpc/\(method)") }

    private func bearer(_ token: String) -> [String: String] { ["Authorization": "Bearer \(token)"] }

    // MARK: Session

    private struct SessionReply: Decodable {
        struct DidDoc: Decodable {
            struct Service: Decodable {
                var id: String
                var serviceEndpoint: String
            }
            var service: [Service]?
        }
        var did: String
        var handle: String
        var accessJwt: String
        var didDoc: DidDoc?
    }

    func createSession(identifier: String, password: String) async throws -> BlueskySession {
        struct Body: Encodable { var identifier: String; var password: String }
        let request = try URLRequest("POST", xrpc(entryway, "com.atproto.server.createSession"),
                                     json: Body(identifier: Self.identifier(identifier), password: password))
        let reply = try await http.decoded(SessionReply.self, from: request)
        let pds = reply.didDoc?.service?.first { $0.id == "#atproto_pds" }
            .flatMap { Self.serverURL($0.serviceEndpoint) }
        return BlueskySession(did: reply.did, handle: reply.handle, accessJwt: reply.accessJwt, pds: pds ?? entryway)
    }

    /// The server from the DID document of the account, only when it is https with a host
    /// (#193). The access token goes to this server, so the app never sends it without TLS.
    static func serverURL(_ text: String) -> URL? {
        guard let url = URL(string: text.trimmingCharacters(in: .whitespaces).trimmingCharacters(in: ["/"])),
              url.scheme?.lowercased() == "https", let host = url.host(), !host.isEmpty,
              url.user == nil, url.password == nil else { return nil }
        return url
    }

    // MARK: Uploads

    func uploadBlob(_ data: Data, mimeType: String, session: BlueskySession) async throws -> BlueskyBlob {
        struct Reply: Decodable { var blob: BlueskyBlob }
        let request = URLRequest("POST", xrpc(session.pds, "com.atproto.repo.uploadBlob"),
                                 headers: bearer(session.accessJwt).merging(["Content-Type": mimeType]) { $1 },
                                 body: data)
        return try await http.decoded(Reply.self, from: request).blob
    }

    /// The state of a video in the video service.
    struct VideoJob: Decodable, Sendable {
        var jobId: String
        var state: String?
        var progress: Int?
        var blob: BlueskyBlob?
        var error: String?
        var message: String?

        /// The service sends the job as it is, or as {"jobStatus": job}.
        static func decode(_ data: Data) throws -> VideoJob {
            struct Wrapped: Decodable { var jobStatus: VideoJob }
            if let wrapped = try? JSONDecoder().decode(Wrapped.self, from: data) { return wrapped.jobStatus }
            return try JSONDecoder().decode(VideoJob.self, from: data)
        }
    }

    struct VideoFailed: LocalizedError {
        var reason: String
        var errorDescription: String? { "Bluesky could not process the video: \(reason)" }
    }

    /// Uploads the video through the video service, which makes it ready to play. When the
    /// service fails, the video goes up as a plain file, as songpost.py does.
    func uploadVideo(_ data: Data, session: BlueskySession,
                     progress: @escaping @MainActor @Sendable (String) -> Void) async throws -> BlueskyBlob {
        do {
            return try await uploadToVideoService(data, session: session, progress: progress)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            await progress("The video service failed. Uploading the video as a file…")
            return try await uploadBlob(data, mimeType: "video/mp4", session: session)
        }
    }

    private func uploadToVideoService(_ data: Data, session: BlueskySession,
                                      progress: @escaping @MainActor @Sendable (String) -> Void) async throws -> BlueskyBlob {
        // The video service needs a token from the PDS for an upload to that PDS.
        struct Token: Decodable { var token: String }
        let expires = Int(Date().timeIntervalSince1970) + 1800
        let authURL = xrpc(session.pds, "com.atproto.server.getServiceAuth").with([
            "aud": "did:web:\(session.pds.host() ?? "bsky.social")",
            "lxm": "com.atproto.repo.uploadBlob",
            "exp": String(expires),
        ])
        let token = try await http.decoded(Token.self, from: URLRequest("GET", authURL, headers: bearer(session.accessJwt))).token

        let uploadURL = xrpc(videoService, "app.bsky.video.uploadVideo")
            .with(["did": session.did, "name": "\(UUID().uuidString.lowercased()).mp4"])
        let upload = URLRequest("POST", uploadURL,
                                headers: bearer(token).merging(["Content-Type": "video/mp4"]) { $1 }, body: data)
        var job: VideoJob
        do {
            let (reply, _) = try await http.checked(upload)
            job = try VideoJob.decode(reply)
        } catch let error as HTTPError where error.status == 409 {
            // The service has this video already. Its reply names the job.
            job = try VideoJob.decode(error.body)
        }

        for _ in 0..<maxPolls {
            if let blob = job.blob { return blob }
            if job.state == "JOB_STATE_FAILED" {
                throw VideoFailed(reason: job.error ?? job.message ?? "no reason given")
            }
            let percent = job.progress.map { " \($0)%" } ?? ""
            await progress("Bluesky is processing the video…\(percent)")
            try await Task.sleep(for: pollInterval)
            let statusURL = xrpc(videoService, "app.bsky.video.getJobStatus").with(["jobId": job.jobId])
            let (reply, _) = try await http.checked(URLRequest("GET", statusURL, headers: bearer(token)))
            job = try VideoJob.decode(reply)
        }
        throw VideoFailed(reason: "it took more than \(maxPolls * Int(pollInterval.components.seconds)) seconds")
    }

    // MARK: Posts

    func createPost(_ record: BlueskyPostRecord, session: BlueskySession) async throws -> RemotePost {
        struct Body: Encodable {
            var repo: String
            var collection = "app.bsky.feed.post"
            var record: BlueskyPostRecord
        }
        let request = try URLRequest("POST", xrpc(session.pds, "com.atproto.repo.createRecord"),
                                     headers: bearer(session.accessJwt), json: Body(repo: session.did, record: record))
        let reply = try await http.decoded(BlueskyPostRecord.StrongRef.self, from: request)
        let rkey = reply.uri.split(separator: "/").last.map(String.init) ?? ""
        return RemotePost(url: "https://bsky.app/profile/\(session.handle)/post/\(rkey)",
                          ids: ["uri": reply.uri, "cid": reply.cid])
    }

    struct OtherAccount: LocalizedError {
        var errorDescription: String? {
            "This post belongs to a different Bluesky account. Log in with that account to delete it."
        }
    }

    /// Deletes a post. `uri` is "at://<did>/app.bsky.feed.post/<rkey>".
    func deletePost(uri: String, session: BlueskySession) async throws {
        let parts = uri.replacing("at://", with: "").split(separator: "/").map(String.init)
        guard parts.count == 3 else { throw URLError(.badURL) }
        guard parts[0] == session.did else { throw OtherAccount() }
        struct Body: Encodable {
            var repo: String
            var collection: String
            var rkey: String
        }
        let request = try URLRequest("POST", xrpc(session.pds, "com.atproto.repo.deleteRecord"),
                                     headers: bearer(session.accessJwt),
                                     json: Body(repo: parts[0], collection: parts[1], rkey: parts[2]))
        _ = try await http.checked(request)
    }
}

/// Posts a clip thread to Bluesky. It logs in one time for each poster.
actor BlueskyPoster: SitePoster {
    nonisolated let site = SocialSite.bluesky
    let api: BlueskyAPI
    private let identifier: String
    private let password: String
    private var session: BlueskySession?
    private let language: String

    /// Bluesky refuses an image of more than about 976 kB.
    static let maxImageBytes = 950_000

    init(api: BlueskyAPI, identifier: String, password: String,
         language: String = Locale.current.language.languageCode?.identifier ?? "en") {
        self.api = api
        self.identifier = identifier
        self.password = password
        self.language = language
    }

    private func currentSession(_ progress: @escaping @MainActor @Sendable (String) -> Void) async throws -> BlueskySession {
        if let session { return session }
        await progress("Logging in…")
        let new = try await api.createSession(identifier: identifier, password: password)
        session = new
        return new
    }

    func postClip(_ thread: ClipThread,
                  progress: @escaping @MainActor @Sendable (String) -> Void) async throws -> RemotePost {
        let session = try await currentSession(progress)
        await progress("Uploading the video…")
        let data = try Data(contentsOf: thread.video)
        let blob = try await api.uploadVideo(data, session: session, progress: progress)
        var size = thread.videoSize
        if size == nil { size = await MediaInfo.videoSize(thread.video) }
        await progress("Posting…")
        let record = BlueskyPostRecord(text: .detected(thread.caption), createdAt: Date(), langs: [language],
                                       embed: .video(blob, alt: thread.videoAlt, size: size))
        return try await api.createPost(record, session: session)
    }

    struct NoParent: LocalizedError {
        var errorDescription: String? { "The record of the first post has no Bluesky ID, so the reply cannot go under it." }
    }

    func postReply(_ thread: ClipThread, to parent: RemotePost,
                   progress: @escaping @MainActor @Sendable (String) -> Void) async throws -> RemotePost {
        guard let uri = parent.ids["uri"], let cid = parent.ids["cid"] else { throw NoParent() }
        let session = try await currentSession(progress)
        var embed: BlueskyPostRecord.Embed?
        if let cover = thread.cover, let original = try? Data(contentsOf: cover),
           let image = MediaInfo.jpeg(original, maxBytes: Self.maxImageBytes) {
            await progress("Uploading the cover…")
            let blob = try await api.uploadBlob(image, mimeType: "image/jpeg", session: session)
            embed = .image(blob, alt: thread.coverAlt, size: MediaInfo.imageSize(image))
        }
        await progress("Posting the reply…")
        let root = BlueskyPostRecord.StrongRef(uri: uri, cid: cid)
        let record = BlueskyPostRecord(text: .linksReply(thread.reply ?? ""), createdAt: Date(), langs: [language],
                                       reply: .init(root: root, parent: root), embed: embed)
        return try await api.createPost(record, session: session)
    }

    func delete(_ post: RemotePost) async throws {
        guard let uri = post.ids["uri"] else { return }
        let session = try await currentSession { _ in }
        try await api.deletePost(uri: uri, session: session)
    }
}
