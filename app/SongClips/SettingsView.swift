import Photos
import SwiftUI

/// The app settings (⌘,).
struct SettingsView: View {
    static let toolsSection = "tools"

    @AppStorage(PhotosSettings.enabledKey) private var photosEnabled = true
    @AppStorage(PhotosSettings.albumNameKey) private var albumName = ""
    @State private var access = PHPhotoLibrary.authorizationStatus(for: .readWrite)

    var body: some View {
        ScrollViewReader { proxy in
            Form {
                Section {
                    Toggle("Add new clips to Photos", isOn: $photosEnabled)
                    TextField("Album", text: $albumName, prompt: Text(PhotosSettings.defaultAlbumName))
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
                MastodonAccountSection()
                SpotifySection()
                AppUpdatesSection()
                HelperToolsSection()
                    .id(SettingsView.toolsSection)
            }
            .formStyle(.grouped)
            #if DEBUG
            // Test hook: -SCSettingsScroll bottom shows the end of the form. The top of Download Tools
            // goes to the top edge, so the whole section shows (the scroll stops at the end of the form).
            .task {
                guard UserDefaults.standard.string(forKey: "SCSettingsScroll") == "bottom" else { return }
                try? await Task.sleep(for: .seconds(0.5))
                proxy.scrollTo(SettingsView.toolsSection, anchor: .top)
            }
            #endif
        }
        .frame(width: 480, height: 720)
        .onAppear { access = PHPhotoLibrary.authorizationStatus(for: .readWrite) }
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

/// Updates of the app itself (#176), with Sparkle. Only builds with the updater show the section.
struct AppUpdatesSection: View {
    @Bindable private var updater = AppUpdater.shared

    var body: some View {
        if updater.isAvailable {
            Section {
                Toggle("Check for updates automatically", isOn: $updater.automaticallyChecks)
                Toggle("Download and install updates automatically", isOn: $updater.automaticallyDownloads)
                    .disabled(!updater.automaticallyChecks)
                LabeledContent("Last check", value: AppUpdater.lastCheckText(updater.lastCheck))
                Button("Check for Updates…") { updater.checkForUpdates() }
                    .disabled(!updater.canCheckForUpdates)
            } header: {
                Text("App Updates")
            } footer: {
                Text("\(AppInfo.name) checks GitHub once a day for a new version. Each update is signed, and it installs when you quit the app.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

/// The versions of yt-dlp and deno, and a button that checks for a newer yt-dlp and installs it (#28).
struct HelperToolsSection: View {
    @State private var version: String?
    @State private var message: String?
    @State private var isUpdating = false
    /// The last update check, from the check at launch or Check for Updates.
    @State private var lastCheck = UserDefaults.standard.object(forKey: HelperTools.lastCheckKey) as? Date
    private let tools = HelperTools.app
    private var denoFound: Bool { tools.deno() != nil }

    var body: some View {
        Section {
            LabeledContent("YouTube downloader", value: HelperTools.downloaderText(version: version))
            LabeledContent("Status", value: isUpdating ? "Checking…" : HelperTools.updateStatus(lastCheck: lastCheck, now: .now,
                                                                                                canUpdate: tools.canUpdate))
            LabeledContent {
                Text(HelperTools.helperText(denoFound: denoFound))
            } label: {
                Text("YouTube helper")
                // A second text in the label shows under the row, in the secondary style.
                if !denoFound { Text(HelperTools.denoMissingText(canUpdate: tools.canUpdate)) }
            }
            HStack {
                // The app cannot know of a newer version without a check, so the button says "Check".
                Button("Check for Updates", action: update)
                    .disabled(isUpdating || !tools.canUpdate)
                    .help("Check for a newer yt-dlp and install it")
                if isUpdating { ProgressView().controlSize(.small) }
            }
        } header: {
            Text("Download Tools")
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                Text(HelperTools.toolsFooter(canUpdate: tools.canUpdate))
                if let message { Text(message) }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .task { version = (try? await tools.ytDLPVersion()) ?? "not found" }
    }

    private func update() {
        isUpdating = true
        message = nil
        Task {
            do {
                let before = version
                let after = try await tools.updateYTDLP()
                version = after
                message = after == before ? "yt-dlp is up to date." : "yt-dlp is now version \(after)."
                lastCheck = .now
                UserDefaults.standard.set(lastCheck, forKey: HelperTools.lastCheckKey)
            } catch {
                message = error.localizedDescription
            }
            isUpdating = false
        }
    }
}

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
