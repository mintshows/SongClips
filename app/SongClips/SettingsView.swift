import Photos
import SwiftUI

/// The app settings (⌘,).
struct SettingsView: View {
    @AppStorage(PhotosSettings.enabledKey) private var photosEnabled = true
    @AppStorage(PhotosSettings.albumNameKey) private var albumName = ""
    @State private var access = PHPhotoLibrary.authorizationStatus(for: .readWrite)
    @AppStorage(MastodonServer.key) private var mastodonServer = ""

    var body: some View {
        Form {
            Section {
                Toggle("Add new clips to Photos", isOn: $photosEnabled)
                TextField("Album", text: $albumName, prompt: Text(AppInfo.name))
                    .disabled(!photosEnabled)
                LabeledContent("Photos access", value: accessText)
            } header: {
                Text("Photos")
            } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Each new clip goes into this album. With iCloud Photos on, the album shows on your iPhone too. To make the album, the app needs full Photos access.")
                    if access == .denied || access == .restricted || access == .limited {
                        Button("Open Photos Privacy Settings") {
                            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Photos")!)
                        }
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            BlueskyAccountSection()
            Section {
                TextField("Mastodon server", text: $mastodonServer, prompt: Text(MastodonServer.fallback))
            } header: {
                Text("Sites")
            } footer: {
                Text(mastodonFooter)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 480, height: 560)
        .onAppear { access = PHPhotoLibrary.authorizationStatus(for: .readWrite) }
    }

    private var mastodonFooter: String {
        if !mastodonServer.isEmpty, MastodonServer.normalized(mastodonServer) == nil {
            return "This is not a server name. Type a name like mastodon.social."
        }
        return "The server of your Mastodon account. The Share screen opens Mastodon there."
    }

    private var accessText: String {
        switch access {
        case .authorized: "Full access"
        case .limited: "Limited access"
        case .denied: "Off"
        case .restricted: "Not allowed on this Mac"
        case .notDetermined: "Asked when the first clip is saved"
        @unknown default: "Unknown"
        }
    }
}
