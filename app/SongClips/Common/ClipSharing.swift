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
        pasteboard.clearContents()
        return pasteboard.writeObjects([url as NSURL])
    }

    static func showInFinder(_ url: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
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

/// The system share menu for a clip video (Messages, Mail, AirDrop, Notes and installed apps).
struct ClipShareLink<Label: View>: View {
    var summary: ClipSummary
    @ViewBuilder var label: () -> Label

    var body: some View {
        if let url = ClipSharing.videoURL(of: summary) {
            ShareLink(item: url, preview: SharePreview("\(summary.song.artist) – \(summary.song.title)",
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
