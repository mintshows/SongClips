import Foundation

extension SocialSite {
    /// The sites that the app can post to directly, after a login in Settings.
    static let directPostingSites: [SocialSite] = [.bluesky, .mastodon]

    var supportsDirectPosting: Bool { Self.directPostingSites.contains(self) }
}

/// The accounts for direct posting. The Share screen asks it which sites post directly.
@MainActor protocol PostingAccounts: AnyObject {
    /// The account name, for example "@name.bsky.social", when the app can post to the site
    /// directly. Nil means: the site opens in a browser.
    func accountName(for site: SocialSite) -> String?
    /// A poster for the site. It reads the password or token from the Keychain.
    func poster(for site: SocialSite) throws -> any SitePoster
}

struct NotLoggedIn: LocalizedError {
    var site: SocialSite
    var errorDescription: String? { "The app is not logged in to \(site.name). Log in under Settings." }
}

/// The accounts of the app. Names are in UserDefaults. Passwords and tokens are in the Keychain.
@MainActor final class AppAccounts: PostingAccounts {
    let defaults: UserDefaults
    let secrets: any SecretStore
    let http: any HTTPClient

    init(defaults: UserDefaults = .standard, secrets: any SecretStore = KeychainStore.app,
         http: any HTTPClient = URLSessionHTTPClient()) {
        self.defaults = defaults
        self.secrets = secrets
        self.http = http
    }

    func accountName(for site: SocialSite) -> String? {
        switch site {
        case .bluesky: BlueskyLogin.handle(in: defaults).map { "@\($0)" }
        case .mastodon: MastodonLogin.accountName(in: defaults)
        default: nil
        }
    }

    func poster(for site: SocialSite) throws -> any SitePoster {
        switch site {
        case .bluesky:
            guard let handle = BlueskyLogin.handle(in: defaults),
                  let password = try secrets.secret(for: BlueskyLogin.passwordAccount) else { throw NotLoggedIn(site: site) }
            return BlueskyPoster(api: BlueskyAPI(http: http), identifier: handle, password: password)
        case .mastodon:
            guard let server = MastodonLogin.server(in: defaults),
                  let token = try secrets.secret(for: MastodonLogin.tokenAccount) else { throw NotLoggedIn(site: site) }
            return MastodonPoster(api: MastodonAPI(http: http), server: server, token: token)
        default:
            throw NotLoggedIn(site: site)
        }
    }
}

/// The Bluesky login: the handle in UserDefaults and the app password in the Keychain.
enum BlueskyLogin {
    static let handleKey = "blueskyHandle"
    static let passwordAccount = "bluesky.appPassword"

    static func handle(in defaults: UserDefaults) -> String? {
        defaults.string(forKey: handleKey).flatMap { $0.isEmpty ? nil : $0 }
    }

    struct NotAppPassword: LocalizedError {
        var errorDescription: String? {
            "Use an app password (xxxx-xxxx-xxxx-xxxx), not the password of your account."
        }
    }

    /// Checks the login with Bluesky. When it is correct, the app keeps it. Returns the handle.
    @MainActor static func logIn(identifier: String, password: String, api: BlueskyAPI,
                                 secrets: any SecretStore, defaults: UserDefaults) async throws -> String {
        let password = password.trimmingCharacters(in: .whitespaces)
        guard BlueskyAPI.isAppPassword(password) else { throw NotAppPassword() }
        let session = try await api.createSession(identifier: identifier, password: password)
        try secrets.setSecret(password, for: passwordAccount)
        defaults.set(session.handle, forKey: handleKey)
        return session.handle
    }

    @MainActor static func logOut(secrets: any SecretStore, defaults: UserDefaults) throws {
        try secrets.deleteSecret(for: passwordAccount)
        defaults.removeObject(forKey: handleKey)
    }
}
