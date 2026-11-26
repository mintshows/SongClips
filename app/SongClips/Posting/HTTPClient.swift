import Foundation

/// Sends HTTP requests for direct posting. The app uses `URLSessionHTTPClient`. The tests use a
/// fake client, so no test sends a request to a real site.
protocol HTTPClient: Sendable {
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

struct URLSessionHTTPClient: HTTPClient {
    /// Long timeouts, because a video upload can take minutes on a slow line.
    static let session: URLSession = {
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 300
        configuration.timeoutIntervalForResource = 900
        return URLSession(configuration: configuration)
    }()

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await Self.session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        return (data, http)
    }
}

/// A reply from a site with a status that is not 2xx.
struct HTTPError: LocalizedError, Equatable {
    var status: Int
    var body: Data
    var url: URL?

    /// The message from the site, when its reply has one. Bluesky sends {"error", "message"}.
    /// Mastodon sends {"error", "error_description"}.
    var siteMessage: String? {
        guard let object = try? JSONSerialization.jsonObject(with: body) as? [String: Any] else { return nil }
        return [object["message"], object["error_description"], object["error"]]
            .lazy.compactMap { $0 as? String }.first { !$0.isEmpty }
    }

    var errorDescription: String? {
        let host = url?.host() ?? "The site"
        if let siteMessage { return "\(host): \(siteMessage) (HTTP \(status))" }
        let text = String(decoding: body.prefix(300), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? "\(host) replied with HTTP \(status)." : "\(host) replied with HTTP \(status): \(text)"
    }
}

extension HTTPClient {
    /// Sends the request. A status that is not 2xx throws `HTTPError`.
    func checked(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await send(request)
        guard (200..<300).contains(response.statusCode) else {
            throw HTTPError(status: response.statusCode, body: data, url: request.url)
        }
        return (data, response)
    }

    /// Sends the request and decodes the JSON reply.
    func decoded<T: Decodable>(_ type: T.Type, from request: URLRequest) async throws -> T {
        let (data, _) = try await checked(request)
        return try JSONDecoder().decode(T.self, from: data)
    }
}

extension URLRequest {
    /// The name of the app in each request. It has no personal data.
    static let userAgent = "SongClips/1.0"

    init(_ method: String, _ url: URL, headers: [String: String] = [:], body: Data? = nil) {
        self.init(url: url)
        httpMethod = method
        httpBody = body
        setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        for (name, value) in headers { setValue(value, forHTTPHeaderField: name) }
    }

    /// A request with a JSON body.
    init<Body: Encodable>(_ method: String, _ url: URL, headers: [String: String] = [:], json: Body) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        self.init(method, url, headers: headers.merging(["Content-Type": "application/json"]) { $1 },
                  body: try encoder.encode(json))
    }
}

extension URL {
    /// The URL with the query items added.
    /// A "+" in a value is escaped too, because many servers read a plain "+" as a space.
    func with(_ items: [String: String]) -> URL {
        let url = appending(queryItems: items.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) })
        guard var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return url }
        parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return parts.url ?? url
    }
}
