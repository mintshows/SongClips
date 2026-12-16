import Photos
import SwiftUI

/// The Settings tab of the iPhone (#207, #209, #213): Photos, the logins, Spotify, the yt-dlp
/// engine with its update, and About.
struct SettingsScreen: View {
    @AppStorage(PhotosSettings.enabledKey) private var photosEnabled = true
    @AppStorage(PhotosSettings.albumNameKey) private var albumName = ""
    @State private var access = PHPhotoLibrary.authorizationStatus(for: .readWrite)
    @Environment(\.openURL) private var openURL

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
            Form {
                Section {
                    Toggle("Add new clips to Photos", isOn: $photosEnabled)
                    TextField("Album", text: $albumName, prompt: Text(PhotosSettings.defaultAlbumName))
                        .disabled(!photosEnabled)
                    LabeledContent("Photos access", value: accessText)
                    if access == .denied || access == .restricted || access == .limited {
                        Button("Open Settings") {
                            if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                        }
                    }
                } header: {
                    Text("Photos")
                } footer: {
                    Text("Each new clip goes into this album. To make the album, the app needs full Photos access.")
                }
                BlueskyAccountSection()
                MastodonAccountSection()
                SpotifySection()
                EngineSection()
                    .id("engine")
                Section("About") {
                    LabeledContent("App", value: AppInfo.name)
                    LabeledContent("Version", value: AppInfo.versionText)
                }
            }
            .navigationTitle("Settings")
            .onAppear { access = PHPhotoLibrary.authorizationStatus(for: .readWrite) }
            #if DEBUG
            // Test hook: -SCSettingsEngine YES (or -SCForceYTDLPUpdate YES) shows the engine section.
            .task {
                let defaults = UserDefaults.standard
                guard defaults.bool(forKey: "SCSettingsEngine") || defaults.bool(forKey: "SCForceYTDLPUpdate") else { return }
                try? await Task.sleep(for: .seconds(0.5))
                proxy.scrollTo("engine", anchor: .top)
            }
            #endif
            }
        }
    }

    private var accessText: String {
        switch access {
        case .authorized: "Full access"
        case .limited: "Limited access"
        case .denied: "Off"
        case .restricted: "Not allowed on this iPhone"
        case .notDetermined: "Asked when the first clip is saved"
        @unknown default: "Unknown"
        }
    }
}

/// yt-dlp in the embedded Python, and its update from PyPI (#213). The app bundle cannot change,
/// so an update goes into Application Support and loads at the next start of the app.
private struct EngineSection: View {
    @State private var versions: PythonRuntime.Versions?
    @State private var startError: String?
    @State private var isChecking = false
    @State private var message: String?
    @State private var errorMessage: String?
    @State private var hasUpdate = PhoneYTDLP.hasUpdate

    var body: some View {
        Section {
            LabeledContent("yt-dlp", value: ytDLPText)
            LabeledContent("Python", value: versions?.python ?? (startError == nil ? "Starting…" : "Did not start"))
            if let error = versions?.updateError {
                ErrorText("The update did not load, so the app uses its own yt-dlp. \(error)").font(.footnote)
            }
            if let startError {
                ErrorText(startError).font(.footnote)
            }
            HStack {
                Button(isChecking ? "Checking…" : "Check for Updates", action: check)
                    .disabled(isChecking || versions == nil)
                if isChecking {
                    Spacer()
                    ProgressView()
                }
            }
            if hasUpdate {
                Button("Use the App's yt-dlp", role: .destructive, action: removeUpdate)
                    .disabled(isChecking)
            }
            if let message {
                Text(message).font(.footnote).foregroundStyle(.secondary)
            }
            if let errorMessage {
                ErrorText(errorMessage).font(.footnote)
            }
        } header: {
            Text("YouTube Engine")
        } footer: {
            Text("The app runs yt-dlp in its own Python. YouTube changes often, so a new yt-dlp can fix a search or a download that fails. An update loads when you open the app again.")
        }
        .task { await load() }
        #if DEBUG
        // Test hook: -SCForceYTDLPUpdate YES installs the newest yt-dlp, also when it is the same version.
        .task {
            guard UserDefaults.standard.bool(forKey: "SCForceYTDLPUpdate") else { return }
            await load()
            await runUpdate(force: true)
        }
        #endif
    }

    private var ytDLPText: String {
        guard let versions else { return startError == nil ? "Starting…" : "Did not start" }
        return versions.updated == true ? "\(versions.ytDLP) (update)" : versions.ytDLP
    }

    private func load() async {
        do {
            versions = try await PhoneYTDLP.runtimeVersions()
        } catch {
            startError = error.localizedDescription
        }
    }

    private func check() {
        Task { await runUpdate(force: false) }
    }

    private func runUpdate(force: Bool) async {
        isChecking = true
        message = nil
        errorMessage = nil
        defer { isChecking = false }
        do {
            let result = try await PhoneYTDLP.update(force: force)
            hasUpdate = PhoneYTDLP.hasUpdate
            message = result.isUpdated
                ? "yt-dlp \(result.version) is ready. Close the app and open it again to use it."
                : "yt-dlp \(result.version) is the newest version."
            print("AUTOTEST ytdlp update: \(result.status) \(result.version)")
        } catch {
            errorMessage = "The update failed: \(error.localizedDescription)"
            print("AUTOTEST ytdlp update failed: \(error.localizedDescription)")
        }
    }

    private func removeUpdate() {
        do {
            try PhoneYTDLP.removeUpdate()
            hasUpdate = false
            message = "The app uses its own yt-dlp after you open it again."
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
