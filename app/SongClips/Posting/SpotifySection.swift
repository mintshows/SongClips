import SwiftUI

/// The optional Spotify app for exact Spotify links (issue #18).
struct SpotifySection: View {
    @AppStorage(SpotifySettings.clientIdKey) private var savedId = ""
    @State private var clientId = ""
    @State private var secret = ""
    @State private var errorMessage: String?

    var body: some View {
        Section {
            if savedId.isEmpty {
                TextField("Client ID", text: $clientId, prompt: Text("From the Spotify dashboard"))
                SecureField("Client secret", text: $secret, prompt: Text("Kept in the Keychain"))
                HStack {
                    if let errorMessage {
                        ErrorText(errorMessage).font(.caption)
                    }
                    Spacer()
                    Button("Save", action: save)
                        .disabled(clientId.trimmingCharacters(in: .whitespaces).isEmpty
                                  || secret.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            } else {
                LabeledContent("Client ID") {
                    HStack {
                        Text(savedId).lineLimit(1).truncationMode(.middle)
                        Button("Remove", action: remove)
                    }
                }
                if let errorMessage {
                    ErrorText(errorMessage).font(.caption)
                }
            }
        } header: {
            Text("Spotify links (optional)")
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                Text("Without a Spotify app, the app finds most Spotify links through MusicBrainz and song.link. With one, the app asks Spotify when MusicBrainz and song.link find no Spotify link. The secret is in the Keychain.")
                    .foregroundStyle(.secondary)
                if savedId.isEmpty {
                    Link("Make a Spotify app", destination: URL(string: "https://developer.spotify.com/dashboard")!)
                }
            }
            .font(.caption)
        }
    }

    private func save() {
        do {
            try SpotifySettings.save(SpotifyCredentials(clientId: clientId.trimmingCharacters(in: .whitespaces),
                                                        clientSecret: secret.trimmingCharacters(in: .whitespaces)))
            clientId = ""
            secret = ""
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func remove() {
        do {
            try SpotifySettings.remove()
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
