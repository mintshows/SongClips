import SwiftUI

/// Song Clips for iPhone (#202). A personal build, installed from Xcode; it is not on the App Store.
/// Phase 1 (#203) has only the yt-dlp test screen.
@main
struct SongClipsPhoneApp: App {
    var body: some Scene {
        WindowGroup {
            YTDLPTestView()
        }
    }
}
