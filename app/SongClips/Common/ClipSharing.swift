import AppKit
import SwiftUI

/// Sharing a clip from the Mac: the system share menu, AirDrop, Copy and Show in Finder.
enum ClipSharing {
    /// The video file of the clip, when it has one.
    static func videoURL(of summary: ClipSummary) -> URL? {
        summary.render(.video).map { AppInfo.fileURL(forLibraryPath: $0.path) }
    }

    /// Puts the file on the pasteboard, so Paste in Finder, Messages or Mail adds the video.
    @discardableResult
    static func copyFile(_ url: URL, to pasteboard: NSPasteboard = .general) -> Bool {
        copyFiles([url], to: pasteboard)
    }

    @discardableResult
    static func copyFiles(_ urls: [URL], to pasteboard: NSPasteboard = .general) -> Bool {
        pasteboard.clearContents()
        return pasteboard.writeObjects(urls.map { $0 as NSURL })
    }

    static func showInFinder(_ url: URL) {
        showInFinder([url])
    }

    static func showInFinder(_ urls: [URL]) {
        NSWorkspace.shared.activateFileViewerSelecting(urls)
    }

    /// Opens the videos in the app for videos, normally QuickTime Player.
    static func open(_ urls: [URL]) {
        for url in urls { NSWorkspace.shared.open(url) }
    }

    /// The video files of the clips that have one.
    static func videoURLs(of summaries: [ClipSummary]) -> [URL] {
        summaries.compactMap(videoURL(of:))
    }

    // MARK: Drag out (issue #68)

    /// The item for a drag of the clip to Finder, Messages, Mail or another app: the video file.
    /// With `allFiles`, a folder with the video, the cover and the links file, named for the song.
    static func dragItem(for summary: ClipSummary, allFiles: Bool) -> NSItemProvider {
        if !allFiles, let video = videoURL(of: summary) {
            return NSItemProvider(contentsOf: video) ?? NSItemProvider()
        }
        let folder = AppInfo.fileURL(forLibraryPath: summary.clip.folderPath)
        guard let named = try? namedCopy(of: folder, name: folderName(for: summary)) else {
            return NSItemProvider(contentsOf: folder) ?? NSItemProvider()
        }
        return NSItemProvider(contentsOf: named) ?? NSItemProvider()
    }

    /// "Artist – Song", without the characters that a file name cannot have.
    static func folderName(for summary: ClipSummary) -> String {
        let name = "\(summary.song.artist) – \(summary.song.title)"
        return name.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
    }

    /// The temporary folder for the drag folders.
    static var dragFolder: URL { FileManager.default.temporaryDirectory.appending(path: "Drag", directoryHint: .isDirectory) }

    /// A folder with the files of `folder` under a readable name, in the temporary folder. The
    /// files are hard links, so the folder uses no more disk space. The drag folders of earlier
    /// drags are removed after an hour (#193).
    static func namedCopy(of folder: URL, name: String, in base: URL = dragFolder) throws -> URL {
        let fm = FileManager.default
        removeOldDragFolders(in: base)
        let target = base.appending(path: UUID().uuidString, directoryHint: .isDirectory)
            .appending(path: name, directoryHint: .isDirectory)
        try fm.createDirectory(at: target, withIntermediateDirectories: true)
        for file in try fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) {
            let link = target.appending(path: file.lastPathComponent)
            do {
                try fm.linkItem(at: file, to: link)
            } catch {
                try fm.copyItem(at: file, to: link)
            }
        }
        return target
    }

    /// Removes the drag folders that are older than `age`. The app of the drop can read the
    /// files some time after the drop, so a new drag folder stays. A hard link is only a name,
    /// so this never changes the clip in the library.
    static func removeOldDragFolders(in base: URL = dragFolder, olderThan age: TimeInterval = 60 * 60, now: Date = .now) {
        let fm = FileManager.default
        guard let folders = try? fm.contentsOfDirectory(at: base, includingPropertiesForKeys: [.creationDateKey]) else { return }
        for folder in folders {
            let made = (try? folder.resourceValues(forKeys: [.creationDateKey]))?.creationDate ?? .distantPast
            if now.timeIntervalSince(made) >= age { try? fm.removeItem(at: folder) }
        }
    }

    /// False when AirDrop is not available on this Mac, or cannot send this file.
    static func canAirDrop(_ url: URL) -> Bool {
        NSSharingService(named: .sendViaAirDrop)?.canPerform(withItems: [url]) ?? false
    }

    /// Opens the AirDrop window for the file.
    static func airDrop(_ url: URL) {
        NSSharingService(named: .sendViaAirDrop)?.perform(withItems: [url])
    }
}

/// The system share menu for the videos of several clips.
struct ClipsShareLink<Label: View>: View {
    var summaries: [ClipSummary]
    @ViewBuilder var label: () -> Label

    var body: some View {
        let urls = ClipSharing.videoURLs(of: summaries)
        if urls.count == 1, let summary = summaries.first(where: { ClipSharing.videoURL(of: $0) != nil }) {
            ClipShareLink(summary: summary, label: label)
        } else if !urls.isEmpty {
            ShareLink(items: urls) { url in
                SharePreview(url.deletingPathExtension().lastPathComponent, image: Image(systemName: "music.note"))
            } label: {
                label()
            }
        }
    }
}

/// The system share menu for a clip video (Messages, Mail, AirDrop, Notes and installed apps).
struct ClipShareLink<Label: View>: View {
    var summary: ClipSummary
    @ViewBuilder var label: () -> Label

    var body: some View {
        if let url = ClipSharing.videoURL(of: summary) {
            // The links post goes with the video, for example as the text of a mail (issue #73).
            ShareLink(item: url, message: Text(summary.clip.caption ?? ""),
                      preview: SharePreview("\(summary.song.artist) – \(summary.song.title)",
                                            image: Image(systemName: "music.note"))) {
                label()
            }
        }
    }
}

/// The share actions as menu items, for context menus.
struct ClipShareMenuItems: View {
    var summary: ClipSummary

    var body: some View {
        if let url = ClipSharing.videoURL(of: summary) {
            ClipShareLink(summary: summary) { Text("Share") }
            if ClipSharing.canAirDrop(url) {
                Button("AirDrop…") { ClipSharing.airDrop(url) }
            }
            Button("Copy Video") { ClipSharing.copyFile(url) }
            Button("Show in Finder") { ClipSharing.showInFinder(url) }
        }
    }
}

/// The share actions as buttons, for the Make screen and the Library detail panel.
struct ClipShareButtons: View {
    var summary: ClipSummary
    /// Shows a short confirmation, for example after Copy Video.
    @State private var copied = false

    var body: some View {
        if let url = ClipSharing.videoURL(of: summary) {
            ClipShareLink(summary: summary) {
                Label("Share…", systemImage: "square.and.arrow.up")
            }
            .help("Share the video with Messages, Mail, AirDrop, Notes or another app")
            if ClipSharing.canAirDrop(url) {
                Button {
                    ClipSharing.airDrop(url)
                } label: {
                    Label("AirDrop", systemImage: "dot.radiowaves.left.and.right")
                }
                .help("Send the video to a nearby iPhone, iPad or Mac")
            }
            Button {
                copied = ClipSharing.copyFile(url)
            } label: {
                Label(copied ? "Copied" : "Copy Video", systemImage: copied ? "checkmark" : "doc.on.doc")
            }
            .help("Copy the video file, then paste it in Finder, Messages or Mail")
            .task(id: copied) {
                guard copied else { return }
                try? await Task.sleep(for: .seconds(2))
                copied = false
            }
            Button {
                ClipSharing.showInFinder(url)
            } label: {
                Label("Show in Finder", systemImage: "folder")
            }
        }
    }
}
