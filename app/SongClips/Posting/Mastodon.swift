import CryptoKit
import Foundation

// Direct posting to Mastodon (issue #15), ported from songpost.py.
// The login is OAuth: the app registers itself on the server, then the person logs in on the
// server's own page. The app keeps the access token in the Keychain.

/// The app registration on one Mastodon server.
struct MastodonClient: Codable, Equatable, Sendable {
    var clientId: String
    var clientSecret: String
    var redirectURI: String

    enum CodingKeys: String, CodingKey {
        case clientId = "client_id"
        case clientSecret = "client_secret"
        case redirectURI = "redirect_uri"
    }
}

/// The Mastodon HTTP API calls that the app uses.
struct MastodonAPI: Sendable {
    var http: any HTTPClient
    var pollInterval: Duration = .seconds(2)
    /// 300 checks at 2 seconds: 10 minutes.
    var maxPolls = 300

    static let scopes = "write:statuses write:media read:accounts"
    static let callbackScheme = "songclips"
    static let redirectURI = "\(callbackScheme)://oauth"

    static func base(_ server: String) -> URL { URL(string: "https://\(server)")! }

    private func bearer(_ token: String) -> [String: String] { ["Authorization": "Bearer \(token)"] }

    // MARK: Login

    func registerApp(server: String) async throws -> MastodonClient {
        struct Body: Encodable {
            var client_name = "Song Clips"
            var redirect_uris = MastodonAPI.redirectURI
            var scopes = MastodonAPI.scopes
        }
        struct Reply: Decodable {
            var client_id: String
            var client_secret: String
        }
        let request = try URLRequest("POST", Self.base(server).appending(path: "api/v1/apps"), json: Body())
        let reply = try await http.decoded(Reply.self, from: request)
        return MastodonClient(clientId: reply.client_id, clientSecret: reply.client_secret, redirectURI: Self.redirectURI)
    }

    /// The login page on the server. The person logs in there and allows the app.
    func authorizeURL(server: String, client: MastodonClient, state: String, codeChallenge: String) -> URL {
        Self.base(server).appending(path: "oauth/authorize").with([
            "client_id": client.clientId,
            "redirect_uri": client.redirectURI,
            "response_type": "code",
            "scope": Self.scopes,
            "state": state,
            "code_challenge": codeChallenge,
            "code_challenge_method": "S256",
        ])
    }

    func token(server: String, client: MastodonClient, code: String, codeVerifier: String) async throws -> String {
        struct Body: Encodable {
            var grant_type = "authorization_code"
            var code: String
            var client_id: String
            var client_secret: String
            var redirect_uri: String
            var code_verifier: String
            var scope = MastodonAPI.scopes
        }
        struct Reply: Decodable { var access_token: String }
        let body = Body(code: code, client_id: client.clientId, client_secret: client.clientSecret,
                        redirect_uri: client.redirectURI, code_verifier: codeVerifier)
        let request = try URLRequest("POST", Self.base(server).appending(path: "oauth/token"), json: body)
        return try await http.decoded(Reply.self, from: request).access_token
    }

    /// The account name, for example "name" (without the server).
    func accountName(server: String, token: String) async throws -> String {
        struct Reply: Decodable { var acct: String }
        let request = URLRequest("GET", Self.base(server).appending(path: "api/v1/accounts/verify_credentials"),
                                 headers: bearer(token))
        return try await http.decoded(Reply.self, from: request).acct
    }

    /// Makes the token invalid on the server.
    func revoke(server: String, client: MastodonClient, token: String) async throws {
        struct Body: Encodable {
            var client_id: String
            var client_secret: String
            var token: String
        }
        let request = try URLRequest("POST", Self.base(server).appending(path: "oauth/revoke"),
                                     json: Body(client_id: client.clientId, client_secret: client.clientSecret, token: token))
        _ = try await http.checked(request)
    }

    // MARK: Media

    struct Media: Decodable, Sendable {
        var id: String
        var url: String?
    }

    struct MediaFailed: LocalizedError {
        var errorDescription: String? { "Mastodon did not finish processing the file in 10 minutes." }
    }

    /// Uploads a file and waits until the server has processed it. Returns the media ID.
    func uploadMedia(server: String, token: String, data: Data, fileName: String, mimeType: String,
                     description: String, progress: @escaping @MainActor @Sendable (String) -> Void) async throws -> String {
        var form = Multipart()
        form.add(field: "description", value: description)
        form.add(file: "file", fileName: fileName, mimeType: mimeType, data: data)
        let request = URLRequest("POST", Self.base(server).appending(path: "api/v2/media"),
                                 headers: bearer(token).merging(["Content-Type": form.contentType]) { $1 }, body: form.finished)
        let (reply, response) = try await http.checked(request)
        var media = try JSONDecoder().decode(Media.self, from: reply)
        var status = response.statusCode
        // 202 and a nil URL: the server still processes the file. 206: the same, when asked again.
        for _ in 0..<maxPolls {
            if status == 200, media.url != nil { return media.id }
            await progress("Mastodon is processing the file…")
            try await Task.sleep(for: pollInterval)
            let check = URLRequest("GET", Self.base(server).appending(path: "api/v1/media/\(media.id)"), headers: bearer(token))
            let (data, response) = try await http.checked(check)
            status = response.statusCode
            if status == 200 { media = try JSONDecoder().decode(Media.self, from: data) }
        }
        throw MediaFailed()
    }

    // MARK: Statuses

    func postStatus(server: String, token: String, text: String, mediaIds: [String], replyTo: String?,
                    visibility: String, language: String) async throws -> RemotePost {
        struct Body: Encodable {
            var status: String
            var media_ids: [String]
            var visibility: String
            var language: String
            var in_reply_to_id: String?
        }
        struct Reply: Decodable {
            var id: String
            var url: String?
            var uri: String?
        }
        let body = Body(status: text, media_ids: mediaIds, visibility: visibility, language: language, in_reply_to_id: replyTo)
        // The key stops a second post when the request is sent again after a network error.
        let request = try URLRequest("POST", Self.base(server).appending(path: "api/v1/statuses"),
                                     headers: bearer(token).merging(["Idempotency-Key": UUID().uuidString]) { $1 },
                                     json: body)
        let reply = try await http.decoded(Reply.self, from: request)
        return RemotePost(url: reply.url ?? reply.uri, ids: ["id": reply.id])
    }

    func deleteStatus(server: String, token: String, id: String) async throws {
        let request = URLRequest("DELETE", Self.base(server).appending(path: "api/v1/statuses/\(id)"), headers: bearer(token))
        do {
            _ = try await http.checked(request)
        } catch let error as HTTPError where error.status == 404 {
            // The post is not on the server any more.
        }
    }
}

/// A multipart/form-data body.
struct Multipart {
    let boundary = "SongClips-\(UUID().uuidString)"
    /// The parts without the closing boundary. `finished` is the complete body.
    private(set) var body = Data()

    var contentType: String { "multipart/form-data; boundary=\(boundary)" }

    mutating func add(field name: String, value: String) {
        body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\"\r\n\r\n\(value)\r\n".utf8))
    }

    mutating func add(file name: String, fileName: String, mimeType: String, data: Data) {
        body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\"; filename=\"\(fileName)\"\r\nContent-Type: \(mimeType)\r\n\r\n".utf8))
        body.append(data)
        body.append(Data("\r\n".utf8))
    }

    /// The body with the closing boundary.
    var finished: Data { body + Data("--\(boundary)--\r\n".utf8) }
}

/// PKCE: a random secret for the login, and its hash for the login page.
struct PKCE: Sendable {
    let verifier: String
    var challenge: String { Self.base64URL(Data(SHA256.hash(data: Data(verifier.utf8)))) }

    init(verifier: String? = nil) {
        if let verifier {
            self.verifier = verifier
        } else {
            var bytes = [UInt8](repeating: 0, count: 32)
            for index in bytes.indices { bytes[index] = UInt8.random(in: 0...255) }
            self.verifier = Self.base64URL(Data(bytes))
        }
    }

    static func base64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

/// Posts a clip thread to Mastodon.
struct MastodonPoster: SitePoster {
    let site = SocialSite.mastodon
    let api: MastodonAPI
    let server: String
    let token: String
    var language = Locale.current.language.languageCode?.identifier ?? "en"

    func postClip(_ thread: ClipThread,
                  progress: @escaping @MainActor @Sendable (String) -> Void) async throws -> RemotePost {
        await progress("Uploading the video…")
        let data = try Data(contentsOf: thread.video)
        let media = try await api.uploadMedia(server: server, token: token, data: data, fileName: thread.video.lastPathComponent,
                                              mimeType: "video/mp4", description: thread.videoAlt, progress: progress)
        await progress("Posting…")
        return try await api.postStatus(server: server, token: token, text: thread.caption, mediaIds: [media],
                                        replyTo: nil, visibility: "public", language: language)
    }

    struct NoParent: LocalizedError {
        var errorDescription: String? { "The record of the first post has no Mastodon ID, so the reply cannot go under it." }
    }

    /// The reply is unlisted, so it shows under the clip post but not again in the public timelines.
    func postReply(_ thread: ClipThread, to parent: RemotePost,
                   progress: @escaping @MainActor @Sendable (String) -> Void) async throws -> RemotePost {
        guard let parentId = parent.ids["id"] else { throw NoParent() }
        var media: [String] = []
        if let cover = thread.cover, let data = try? Data(contentsOf: cover) {
            await progress("Uploading the cover…")
            media.append(try await api.uploadMedia(server: server, token: token, data: data, fileName: cover.lastPathComponent,
                                                   mimeType: "image/jpeg", description: thread.coverAlt, progress: progress))
        }
        await progress("Posting the reply…")
        return try await api.postStatus(server: server, token: token, text: thread.reply ?? "", mediaIds: media,
                                        replyTo: parentId, visibility: "unlisted", language: language)
    }

    func delete(_ post: RemotePost) async throws {
        guard let id = post.ids["id"] else { return }
        try await api.deleteStatus(server: server, token: token, id: id)
    }
}
