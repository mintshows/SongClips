import Foundation

/// App-wide names and folders. The app is called Song Clips (issues #2 and #153). The bundle
/// identifier, folders and stored keys keep the old one-word name, so existing data keeps working.
enum AppInfo {
    /// The ID of the main window, for File > New Window.
    static let mainWindowID = "main"
    /// The window of one clip from the Library (issue #72).
    static let clipWindowID = "clip"
    /// The editor window of one new clip (issue #70).
    static let editorWindowID = "editor"

    /// The name people see. It is also the default name of the Photos album.
    static var name: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "Song Clips"
    }

    /// ~/Library/Application Support/<bundle identifier>/
    /// The folder uses the bundle identifier, not the display name, so a later app rename keeps the library.
    static var supportFolder: URL {
        #if DEBUG
        // Test hook: -SCLibraryRoot /path uses a copy of the library, for example for pictures
        // that delete a clip.
        if let root = UserDefaults.standard.string(forKey: "SCLibraryRoot") {
            return URL(filePath: root, directoryHint: .isDirectory)
        }
        #endif
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let folder = Bundle.main.bundleIdentifier ?? "io.github.mintshows.SongClips"
        return base.appending(path: folder, directoryHint: .isDirectory)
    }

    static var databaseURL: URL { supportFolder.appending(path: "library.sqlite") }
    static var clipsFolder: URL { supportFolder.appending(path: "clips", directoryHint: .isDirectory) }
    static var audioCacheFolder: URL { supportFolder.appending(path: "cache/audio", directoryHint: .isDirectory) }

    /// Turns a path stored in the library (relative to supportFolder) into a file URL.
    static func fileURL(forLibraryPath path: String) -> URL {
        supportFolder.appending(path: path)
    }
}
