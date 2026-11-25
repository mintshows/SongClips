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
                TextField("Handle", text: $identifier, prompt: Text("name.bsky.social"))
                    .textContentType(.username)
                SecureField("App password", text: $password, prompt: Text("xxxx-xxxx-xxxx-xxxx"))
                HStack {
                    if let errorMessage {
                        Text(errorMessage).font(.caption).foregroundStyle(.orange)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer()
                    if isBusy { ProgressView().controlSize(.small) }
                    Button("Log In") { Task { await logIn() } }
                        .disabled(isBusy || identifier.trimmingCharacters(in: .whitespaces).isEmpty || password.isEmpty)
                }
            } else {
                LabeledContent("Account") {
                    HStack {
                        Text("@\(handle)")
                        Button("Log Out", action: logOut)
                    }
                }
                if let errorMessage {
                    Text(errorMessage).font(.caption).foregroundStyle(.orange)
                }
            }
        } header: {
            HStack(spacing: 6) {
                SiteIcon(site: .bluesky, size: 14)
                Text("Bluesky")
            }
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                Text(handle.isEmpty
                     ? "With a login, the Share screen posts the clip to Bluesky directly. Use an app password, not the password of your account. The app keeps it in the Keychain."
                     : "The Share screen posts the clip to this account directly. The app password is in the Keychain.")
                    .foregroundStyle(.secondary)
                if handle.isEmpty {
                    Link("Make an app password in Bluesky", destination: URL(string: "https://bsky.app/settings/app-passwords")!)
                }
            }
            .font(.caption)
        }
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
