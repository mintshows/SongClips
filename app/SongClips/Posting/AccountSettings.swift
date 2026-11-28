import SwiftUI

/// The Bluesky login in Settings: the handle and an app password.
struct BlueskyAccountSection: View {
    @AppStorage(BlueskyLogin.handleKey) private var handle = ""
    @State private var identifier = ""
    @State private var password = ""
    @State private var isBusy = false
    @State private var errorMessage: String?

    var body: some View {
        Section {
            if handle.isEmpty {
                NotLoggedInRow()
                TextField("Handle", text: $identifier, prompt: Text("name.bsky.social"))
                    .textContentType(.username)
                SecureField("App password", text: $password, prompt: Text("xxxx-xxxx-xxxx-xxxx"))
                // The help for the app password is next to its field, not in the footer.
                VStack(alignment: .leading, spacing: 4) {
                    Text("Use an app password, not the password of your account. The app keeps it in the Keychain.")
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Link("Make an app password in Bluesky", destination: URL(string: "https://bsky.app/settings/app-passwords")!)
                }
                .font(.caption)
                HStack {
                    let missing = Self.missingFieldsNote(identifier: identifier, password: password)
                    if let errorMessage {
                        ErrorText(errorMessage).font(.caption)
                            .fixedSize(horizontal: false, vertical: true)
                    } else if let missing {
                        // Says why Log In is off. The user acts on it, so it is primary text.
                        Text(missing)
                            .font(.caption)
                            .foregroundStyle(.primary)
                    }
                    Spacer()
                    if isBusy { ProgressView().controlSize(.small) }
                    Button("Log In") { Task { await logIn() } }
                        .disabled(isBusy || missing != nil)
                }
            } else {
                LabeledContent("Account") {
                    HStack {
                        Text("@\(handle)")
                        Button("Log Out", action: logOut)
                    }
                }
                if let errorMessage {
                    ErrorText(errorMessage).font(.caption)
                }
            }
        } header: {
            HStack(spacing: 6) {
                SiteIcon(site: .bluesky, size: 14)
                Text("Bluesky")
            }
        } footer: {
            Text(handle.isEmpty
                 ? "With a login, the Share screen posts the clip to Bluesky directly."
                 : "The Share screen posts the clip to this account directly. The app password is in the Keychain.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    /// The note next to the Log In button while a field is empty. Nil when both have a value.
    static func missingFieldsNote(identifier: String, password: String) -> String? {
        identifier.trimmingCharacters(in: .whitespaces).isEmpty || password.isEmpty
            ? "Enter a handle and an app password." : nil
    }

    private func logIn() async {
        isBusy = true
        errorMessage = nil
        defer { isBusy = false }
        do {
            _ = try await BlueskyLogin.logIn(identifier: identifier, password: password,
                                             api: BlueskyAPI(http: URLSessionHTTPClient()),
                                             secrets: KeychainStore.app, defaults: .standard)
            password = ""
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func logOut() {
        do {
            try BlueskyLogin.logOut(secrets: KeychainStore.app, defaults: .standard)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

/// The Mastodon login in Settings: the server, then the login page of that server.
struct MastodonAccountSection: View {
    @AppStorage(MastodonServer.key) private var server = ""
    @AppStorage(MastodonLogin.accountKey) private var account = ""
    @AppStorage(MastodonLogin.accountServerKey) private var accountServer = ""
    @State private var isBusy = false
    @State private var errorMessage: String?
    @State private var authenticator = WebAuthenticator()

    private var api: MastodonAPI { MastodonAPI(http: URLSessionHTTPClient()) }

    var body: some View {
        Section {
            if account.isEmpty || accountServer.isEmpty {
                NotLoggedInRow()
                TextField("Server", text: $server, prompt: Text(MastodonServer.fallback))
                HStack {
                    if let errorMessage {
                        ErrorText(errorMessage).font(.caption)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer()
                    if isBusy { ProgressView().controlSize(.small) }
                    Button("Log In with Mastodon…") { Task { await logIn() } }
                        .disabled(isBusy || MastodonServer.normalized(server.isEmpty ? MastodonServer.fallback : server) == nil)
                }
            } else {
                LabeledContent("Account") {
                    HStack {
                        Text("@\(account)@\(accountServer)")
                        Button("Log Out") { Task { await logOut() } }
                            .disabled(isBusy)
                    }
                }
                if let errorMessage {
                    ErrorText(errorMessage).font(.caption)
                }
            }
        } header: {
            HStack(spacing: 6) {
                SiteIcon(site: .mastodon, size: 14)
                Text("Mastodon")
            }
        } footer: {
            Text(footer)
                .font(.caption)
                .foregroundStyle(server.isEmpty || MastodonServer.normalized(server) != nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(.orange))
        }
    }

    private var footer: String {
        if !account.isEmpty, !accountServer.isEmpty {
            return "The Share screen posts the clip to this account directly. The access token is in the Keychain."
        }
        if !server.isEmpty, MastodonServer.normalized(server) == nil {
            return "This is not a server name. Type a name like mastodon.social."
        }
        return "Log In opens the login page of your server. With a login, the Share screen posts the clip to Mastodon directly. Without one, it opens Mastodon on this server in your browser."
    }

    private func logIn() async {
        isBusy = true
        errorMessage = nil
        defer { isBusy = false }
        do {
            _ = try await MastodonLogin.logIn(server: server.isEmpty ? MastodonServer.fallback : server, api: api,
                                              secrets: KeychainStore.app, defaults: .standard,
                                              authenticate: authenticator.authenticate)
        } catch where WebAuthenticator.isCancel(error) {
            // The person closed the login page.
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func logOut() async {
        isBusy = true
        defer { isBusy = false }
        do {
            try await MastodonLogin.logOut(api: api, secrets: KeychainStore.app, defaults: .standard)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

/// The Account row of a service without a login. With a login, the row shows the account.
private struct NotLoggedInRow: View {
    var body: some View {
        LabeledContent("Account") {
            Text("Not logged in").foregroundStyle(.secondary)
        }
    }
}
