import AppKit

extension Notification.Name {
    /// Starts a new clip with a search. The object is the search text (String).
    static let startNewClip = Notification.Name("SongClips.startNewClip")
}

/// The parts of the app that work without a window (issue #73): Shortcuts, Spotlight and the
/// Services menu use them. The app sets them at launch.
@MainActor
final class AppServices {
    static let shared = AppServices()

    var database: AppDatabase?
    var renders: RenderQueue?
    /// A clip or a search that came before a window was open, for example when a shortcut
    /// launched the app. The first window takes it.
    private(set) var pendingClipID: Int64?
    private(set) var pendingSearch: String?

    /// Shows the clip in the Library of the front window.
    func showClip(_ id: Int64) {
        pendingClipID = id
        NSApp.activate()
        NotificationCenter.default.post(name: .showClipInLibrary, object: id)
    }

    /// Opens New Clip with a search for the text: a song name, or a YouTube or Apple Music link.
    func startNewClip(search text: String) {
        pendingSearch = text
        NSApp.activate()
        NotificationCenter.default.post(name: .startNewClip, object: text)
    }

    /// The clip to show in a window that opens now. Each pending item goes to one window only.
    func takePendingClip() -> Int64? {
        defer { pendingClipID = nil }
        return pendingClipID
    }

    func takePendingSearch() -> String? {
        defer { pendingSearch = nil }
        return pendingSearch
    }

    /// A window got the clip or the search from a notification.
    func clearPending() {
        pendingClipID = nil
        pendingSearch = nil
    }
}

/// The Services menu item "Make a Song Clip" for selected text in any app (issue #73).
final class SongClipsServices: NSObject {
    /// Called by the Services menu. The name matches NSMessage in the Info.plist.
    @objc func makeSongClip(_ pasteboard: NSPasteboard, userData: String?,
                            error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        guard let text = pasteboard.string(forType: .string).flatMap(Self.searchText(from:)) else {
            error.pointee = "The selection has no song name or link." as NSString
            return
        }
        MainActor.assumeIsolated {
            AppServices.shared.startNewClip(search: text)
        }
    }

    /// The search for selected text: the first line that is not empty, at most 200 characters.
    /// A link stays whole, so Find can look it up.
    static func searchText(from selection: String) -> String? {
        let line = selection
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first { !$0.isEmpty }
        guard let line else { return nil }
        return String(line.prefix(200))
    }
}
