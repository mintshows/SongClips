import SwiftUI
import AuthenticationServices
import Foundation

/// The Mastodon login: the account and server in UserDefaults, the access token and the app
/// registration in the Keychain.
enum MastodonLogin {
    static let accountKey = "mastodonAccount"
    static let accountServerKey = "mastodonAccountServer"
    static let tokenAccount = "mastodon.token"

    static func clientAccount(server: String) -> String { "mastodon.client.\(server)" }

    /// "@name@server" when the app is logged in.
    static func accountName(in defaults: UserDefaults) -> String? {
        guard let server = server(in: defaults),
              let account = defaults.string(forKey: accountKey), !account.isEmpty else { return nil }
        return "@\(account)@\(server)"
    }

    static func server(in defaults: UserDefaults) -> String? {
        defaults.string(forKey: accountServerKey).flatMap { $0.isEmpty ? nil : $0 }
    }

    struct BadServer: LocalizedError {
        var errorDescription: String? { "Type the name of your Mastodon server, for example mastodon.social." }
    }

    struct LoginFailed: LocalizedError {
        var reason: String
        var errorDescription: String? { "The Mastodon login did not finish: \(reason)" }
    }

    /// Shows the login page of the server and returns the address that the server sends back.
    typealias Authenticate = @MainActor (_ url: URL, _ callbackScheme: String) async throws -> URL

    /// Logs in on the server: registers the app (one time for each server), shows the login page,
    /// then gets the token. Returns "@name@server".
    @MainActor static func logIn(server text: String, api: MastodonAPI, secrets: any SecretStore,
                                 defaults: UserDefaults, authenticate: Authenticate) async throws -> String {
        guard let server = MastodonServer.normalized(text) else { throw BadServer() }
        let client = try await client(for: server, api: api, secrets: secrets)

        let state = UUID().uuidString
        let pkce = PKCE()
        let page = api.authorizeURL(server: server, client: client, state: state, codeChallenge: pkce.challenge)
        let callback = try await authenticate(page, MastodonAPI.callbackScheme)

        let items = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ name: String) -> String? { items.first { $0.name == name }?.value }
        if let error = value("error") { throw LoginFailed(reason: value("error_description") ?? error) }
        guard value("state") == state else { throw LoginFailed(reason: "the reply of the server does not match the request.") }
        guard let code = value("code") else { throw LoginFailed(reason: "the server sent no code.") }

        let token = try await api.token(server: server, client: client, code: code, codeVerifier: pkce.verifier)
        let account = try await api.accountName(server: server, token: token)
        try secrets.setSecret(token, for: tokenAccount)
        defaults.set(server, forKey: accountServerKey)
        defaults.set(account, forKey: accountKey)
        // The Share screen opens Mastodon in the browser on the same server.
        defaults.set(server, forKey: MastodonServer.key)
        return "@\(account)@\(server)"
    }

    /// The app registration on the server. The app registers one time and keeps it.
    @MainActor static func client(for server: String, api: MastodonAPI, secrets: any SecretStore) async throws -> MastodonClient {
        let key = clientAccount(server: server)
        if let saved = try secrets.secret(for: key), let data = saved.data(using: .utf8),
           let client = try? JSONDecoder().decode(MastodonClient.self, from: data),
           client.redirectURI == MastodonAPI.redirectURI {
            return client
        }
        let client = try await api.registerApp(server: server)
        let json = String(decoding: try JSONEncoder().encode(client), as: UTF8.self)
        try secrets.setSecret(json, for: key)
        return client
    }

    /// Makes the token invalid on the server, when it can, then removes the login.
    @MainActor static func logOut(api: MastodonAPI, secrets: any SecretStore, defaults: UserDefaults) async throws {
        if let server = server(in: defaults), let token = try secrets.secret(for: tokenAccount),
           let client = try? await client(for: server, api: api, secrets: secrets) {
            try? await api.revoke(server: server, client: client, token: token)
        }
        try secrets.deleteSecret(for: tokenAccount)
        defaults.removeObject(forKey: accountKey)
        defaults.removeObject(forKey: accountServerKey)
    }
}

/// Shows a login page in a system browser sheet (`ASWebAuthenticationSession`). The person's
/// browser cookies are used, so a person who is logged in on the server only allows the app.
@MainActor final class WebAuthenticator: NSObject, ASWebAuthenticationPresentationContextProviding {
    private var session: ASWebAuthenticationSession?

    func authenticate(url: URL, callbackScheme: String) async throws -> URL {
        defer { session = nil }
        return try await withCheckedThrowingContinuation { continuation in
            let session = ASWebAuthenticationSession(url: url, callback: .customScheme(callbackScheme),
                                                     completionHandler: Self.completion(resuming: continuation))
            session.presentationContextProvider = self
            session.prefersEphemeralWebBrowserSession = false
            self.session = session
            if !session.start() {
                continuation.resume(throwing: MastodonLogin.LoginFailed(reason: "the login page did not open."))
            }
        }
    }

    /// The completion handler of the session. The session calls it on a background queue
    /// (an XPC reply), not on the main thread. A closure that is made in this main-actor class
    /// is isolated to the main actor, and Swift 6 stops the app when it runs on another queue.
    /// This handler is `@Sendable` and nonisolated, so it can run on any queue.
    nonisolated static func completion(
        resuming continuation: CheckedContinuation<URL, any Error>
    ) -> @Sendable (URL?, (any Error)?) -> Void {
        { url, error in
            if let url {
                continuation.resume(returning: url)
            } else {
                continuation.resume(throwing: error ?? CancellationError())
            }
        }
    }

    nonisolated func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        // The session asks on the main thread. If it asks on another thread, the window is
        // found on the main thread, so the app does not stop.
        let anchor = { MainActor.assumeIsolated { Self.window() } }
        return Thread.isMainThread ? anchor() : DispatchQueue.main.sync(execute: anchor)
    }

    /// The window that shows the login sheet.
    private static func window() -> ASPresentationAnchor {
        #if os(macOS)
        NSApp.keyWindow ?? NSApp.windows.first { $0.isVisible } ?? NSWindow()
        #else
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let windows = scenes.flatMap(\.windows)
        if let window = windows.first(where: \.isKeyWindow) ?? windows.first { return window }
        return scenes.first.map { UIWindow(windowScene: $0) } ?? UIWindow(frame: .zero)
        #endif
    }

    /// True when the person closed the login page.
    static func isCancel(_ error: Error) -> Bool {
        if error is CancellationError { return true }
        let nsError = error as NSError
        return nsError.domain == ASWebAuthenticationSessionErrorDomain
            && nsError.code == ASWebAuthenticationSessionError.canceledLogin.rawValue
    }
}
