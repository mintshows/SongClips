import AppKit
import Testing
@testable import SongClips

@Suite("Share menu")
struct SharingTests {
    @Test func copyFilePutsTheFileOnThePasteboard() throws {
        // A private pasteboard, so the test does not change the clipboard of the person.
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("SongClipsTests-\(UUID().uuidString)"))
        defer { pasteboard.releaseGlobally() }
        let file = FileManager.default.temporaryDirectory.appending(path: "share-\(UUID().uuidString).mp4")
        try Data(count: 4).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }

        #expect(ClipSharing.copyFile(file, to: pasteboard))
        let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]
        #expect(urls?.map(\.standardizedFileURL) == [file.standardizedFileURL])
    }

    @Test func videoURLComesFromTheVideoRender() {
        let song = Song(id: 1, artist: "Radiohead", title: "Reckoner")
        let clip = Clip(id: 1, songId: 1, startSeconds: 0, lengthSeconds: 30)
        let withVideo = ClipSummary(clip: clip, song: song, source: nil,
                                    renders: [Render(clipId: 1, kind: .cover, path: "clips/A/a.jpg"),
                                              Render(clipId: 1, kind: .video, path: "clips/A/a.mp4")], posts: [])
        #expect(ClipSharing.videoURL(of: withVideo) == AppInfo.fileURL(forLibraryPath: "clips/A/a.mp4"))
        let withoutVideo = ClipSummary(clip: clip, song: song, source: nil, renders: [], posts: [])
        #expect(ClipSharing.videoURL(of: withoutVideo) == nil)
    }

    @Test func symbolsExist() {
        for name in ["square.and.arrow.up", "dot.radiowaves.left.and.right", "doc.on.doc", "folder"] {
            #expect(NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil, "\(name)")
        }
    }
}
