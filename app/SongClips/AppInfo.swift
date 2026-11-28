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
    /// The About window (issue #153).
    static let aboutWindowID = "about"

    /// The name people see. It is also the default name of the Photos album
    /// (see `PhotosSettings.defaultAlbumName` for the album from before the rename).
    static var name: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "Song Clips"
    }

    // MARK: Version (issue #153)

    /// The version number, such as "1.0". It is numbers only; the release stage is separate.
    static var version: String { infoText("CFBundleShortVersionString") ?? "" }
    /// The build number, such as "1".
    static var build: String { infoText("CFBundleVersion") ?? "" }
    /// The release stage, such as "beta", from SCReleaseStage in the Info.plist. Nil for a final release.
    static var releaseStage: String? { releaseStage(from: Bundle.main.object(forInfoDictionaryKey: "SCReleaseStage")) }
    static var copyright: String { infoText("NSHumanReadableCopyright") ?? "" }
    static let websiteURL = URL(string: "https://mintshows.com")!

    /// "Version 1.0 beta (1)" for this build.
    static var versionText: String { versionText(version: version, build: build, stage: releaseStage) }

    /// "Version 1.0 beta (1)", or "Version 1.0 (1)" with no stage.
    static func versionText(version: String, build: String, stage: String?) -> String {
        var text = "Version \(version)"
        if let stage = releaseStage(from: stage) { text += " \(stage)" }
        if !build.isEmpty { text += " (\(build))" }
        return text
    }

    /// The stage from an Info.plist value. An empty or missing value means a final release.
    static func releaseStage(from value: Any?) -> String? {
        guard let text = (value as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else {
            return nil
        }
        return text
    }

    private static func infoText(_ key: String) -> String? {
        Bundle.main.object(forInfoDictionaryKey: key) as? String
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
