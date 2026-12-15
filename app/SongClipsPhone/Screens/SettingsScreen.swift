import SwiftUI

/// The Settings tab of the iPhone (#207). Phase 5 adds the accounts, Photos and the yt-dlp update.
struct SettingsScreen: View {
    @State private var engine = "Starting…"

    var body: some View {
        NavigationStack {
            Form {
                Section("About") {
                    LabeledContent("App", value: AppInfo.name)
                    LabeledContent("Version", value: AppInfo.versionText)
                }
                Section {
                    LabeledContent("YouTube engine", value: engine)
                } header: {
                    Text("Engine")
                } footer: {
                    Text("The app runs yt-dlp in its own Python. A JavaScriptCore plugin solves the YouTube challenges.")
                }
            }
            .navigationTitle("Settings")
            .task {
                engine = (try? await PhoneYTDLP.versions()) ?? "Python did not start"
            }
        }
    }
}
