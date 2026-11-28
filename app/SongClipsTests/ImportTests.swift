import Foundation
import Testing
@testable import SongClips

@Suite("Import old clips")
struct ImportTests {
    @Test func readsTheOldFileNames() {
        let verve = OldClipName(fileName: "The Verve - Slide Away (3m02s, 60s)")
        #expect(verve?.artist == "The Verve")
        #expect(verve?.title == "Slide Away")
        #expect(verve?.startSeconds == 182)
        #expect(verve?.lengthSeconds == 60)
        #expect(verve?.isLive == false)
        let live = OldClipName(fileName: "Khruangbin - Maria También (1m00s, live)")
        #expect(live?.startSeconds == 60)
        #expect(live?.lengthSeconds == 30)
        #expect(live?.isLive == true)
        #expect(OldClipName(fileName: "Radiohead - Weird Fishes Arpeggi (4m30s)")?.title == "Weird Fishes Arpeggi")
        #expect(OldClipName(fileName: "A - B - C (0m05s, 15s, live)")?.title == "B - C")
        #expect(OldClipName(fileName: "holiday video") == nil)
    }

    @Test func readsTheLinksText() {
        let links = OldLinksText(text: """
        🎵 The Verve — Slide Away (2016 Remastered)

        Spotify: https://open.spotify.com/track/x
        YouTube: https://www.youtube.com/watch?v=X45hWP_QKt0
        """)
        #expect(links.artist == "The Verve")
        #expect(links.title == "Slide Away (2016 Remastered)")
        #expect(links.youtubeURL == "https://www.youtube.com/watch?v=X45hWP_QKt0")
        #expect(OldLinksText(text: "something else").artist == nil)
    }

    @Test func readsThePostLog() throws {
        let log = """
        {"mastodon": {"posts": [{"id": "1", "url": "https://mstdn.example/@me/1"},
                                {"id": "2", "url": "https://mstdn.example/@me/2"}],
                      "posted_at": "2026-11-18T02:26:46.091696Z"},
         "bluesky": {"posts": [{"uri": "at://x/1", "cid": "c1", "url": "https://bsky.app/1"}],
                     "error": "rate limited"}}
        """
        let posts = OldPostLog.posts(from: Data(log.utf8))
        #expect(posts.map(\.platform) == ["bluesky", "bluesky", "mastodon", "mastodon"])
        #expect(posts[0].status == .posted)
        #expect(posts[0].remoteId == #"{"cid":"c1","uri":"at://x/1"}"#)
        #expect(posts[1].status == .failed)
        #expect(posts[1].part == 2)
        #expect(posts[1].error == "rate limited")
        #expect(posts[3].part == 2)
        #expect(posts[3].url == "https://mstdn.example/@me/2")
        #expect(posts[2].postedAt == OldPostLog.parseDate("2026-11-18T02:26:46Z"))
        #expect(posts[2].postedAt != nil)
        #expect(OldPostLog.posts(from: Data("not json".utf8)).isEmpty)
    }

    @Test func importCopiesFilesAndSkipsThemTheSecondTime() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "import-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let old = root.appending(path: "SocialSongClips/2026-11-17")
        let support = root.appending(path: "support")
        try FileManager.default.createDirectory(at: old, withIntermediateDirectories: true)
        let name = "The Verve - Slide Away (3m02s, 60s)"
        try Data("not a real video".utf8).write(to: old.appending(path: "\(name).mp4"))
        try Data(count: 10).write(to: old.appending(path: "\(name).jpg"))
        try "🎵 The Verve — Slide Away (2016 Remastered)\n\nYouTube: https://www.youtube.com/watch?v=X45hWP_QKt0"
            .write(to: old.appending(path: "\(name).txt"), atomically: true, encoding: .utf8)
        try #"{"mastodon": {"posts": [{"id": "1", "url": "u1"}, {"id": "2", "url": "u2"}]}}"#
            .write(to: old.appending(path: "\(name).posted.json"), atomically: true, encoding: .utf8)
        try Data().write(to: old.appending(path: ".DS_Store"))

        let db = try AppDatabase.inMemory()
        let importer = OldClipImporter(database: db, folder: root.appending(path: "SocialSongClips"), supportFolder: support)
        let first = await importer.run()
        #expect(first == OldClipImporter.Report(imported: 1, skipped: 0, failures: []))

        let summary = try #require(try db.clipSummaries().first)
        #expect(summary.song.title == "Slide Away (2016 Remastered)")
        #expect(summary.clip.startSeconds == 182)
        #expect(summary.clip.lengthSeconds == 60)   // from the name: the fake video has no length
        #expect(summary.clip.importedFrom?.hasSuffix("\(name).mp4") == true)
        #expect(summary.clip.caption?.hasPrefix("🎵 The Verve") == true)
        #expect(summary.source?.youtubeId == "X45hWP_QKt0")
        #expect(summary.renders.map(\.kind) == [.video, .cover, .links])
        #expect(summary.postState == .posted(sites: 1))
        for render in summary.renders {
            #expect(FileManager.default.fileExists(atPath: support.appending(path: render.path).path))
        }
        // The originals stay.
        #expect(FileManager.default.fileExists(atPath: old.appending(path: "\(name).mp4").path))

        let second = await importer.run()
        #expect(second == OldClipImporter.Report(imported: 0, skipped: 1, failures: []))
        #expect(try db.clipSummaries().count == 1)
    }

    @Test @MainActor func theButtonCountsTheClipsThatAreNotInTheLibrary() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "import-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = root.appending(path: "SocialSongClips")
        let day = folder.appending(path: "2026-11-17")
        try FileManager.default.createDirectory(at: day, withIntermediateDirectories: true)
        let db = try AppDatabase.inMemory()
        let model = LibraryModel(database: db, filesRoot: root.appending(path: "support")) { _ in }
        #expect(model.newOldClipCount == nil)

        await model.countOldClips(in: folder)
        #expect(model.newOldClipCount == 0)
        await model.countOldClips(in: root.appending(path: "missing"))
        #expect(model.newOldClipCount == 0)

        try Data("not a real video".utf8).write(to: day.appending(path: "The Verve - Slide Away (3m02s, 60s).mp4"))
        await model.countOldClips(in: folder)
        #expect(model.newOldClipCount == 1)

        _ = await OldClipImporter(database: db, folder: folder, supportFolder: root.appending(path: "support")).run()
        await model.countOldClips(in: folder)
        #expect(model.newOldClipCount == 0)
    }

    @Test func importButtonRule() {
        // Before the first count, the button works.
        #expect(LibraryModel.canImportOldClips(isImporting: false, newClipCount: nil))
        #expect(LibraryModel.canImportOldClips(isImporting: false, newClipCount: 2))
        #expect(!LibraryModel.canImportOldClips(isImporting: false, newClipCount: 0))
        #expect(!LibraryModel.canImportOldClips(isImporting: true, newClipCount: 2))
        #expect(LibraryModel.importOldClipsHelp(isImporting: false, newClipCount: 0).hasPrefix("There are no new clips"))
        #expect(LibraryModel.importOldClipsHelp(isImporting: false, newClipCount: 1).hasPrefix("Import the clip that"))
        #expect(LibraryModel.importOldClipsHelp(isImporting: false, newClipCount: 3).hasPrefix("Import the 3 clips"))
        #expect(LibraryModel.importOldClipsHelp(isImporting: false, newClipCount: nil)
            == "Import the clips that the old scripts saved in iCloud Drive › SocialSongClips")
        #expect(LibraryModel.importOldClipsHelp(isImporting: true, newClipCount: 3).contains("being imported"))
    }

    @Test func messages() {
        typealias Report = OldClipImporter.Report
        #expect(LibraryModel.importMessage(for: Report(), automatic: true) == nil)
        #expect(LibraryModel.importMessage(for: Report(skipped: 3), automatic: true) == nil)
        #expect(LibraryModel.importMessage(for: Report(skipped: 3), automatic: false)?.hasPrefix("All 3 clips") == true)
        #expect(LibraryModel.importMessage(for: Report(imported: 3), automatic: true)?.hasPrefix("Found 3 clips") == true)
        #expect(LibraryModel.importMessage(for: Report(imported: 1), automatic: true)?.contains("copied it") == true)
        #expect(LibraryModel.importMessage(for: Report(failures: ["a.mp4: bad"]), automatic: true)?.contains("a.mp4: bad") == true)
    }
}

/// A check against a copy of real old clips. It runs only when SC_OLD_CLIPS names a folder:
/// TEST_RUNNER_SC_OLD_CLIPS=/path/to/copy xcodebuild test …
@Suite("Import real old clips", .enabled(if: ProcessInfo.processInfo.environment["SC_OLD_CLIPS"] != nil))
struct RealImportCheck {
    @Test func importsACopyOfTheRealFolder() async throws {
        let folder = URL(filePath: ProcessInfo.processInfo.environment["SC_OLD_CLIPS"]!)
        let support = FileManager.default.temporaryDirectory.appending(path: "real-import-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: support) }
        let db = try AppDatabase.inMemory()
        let report = await OldClipImporter(database: db, folder: folder, supportFolder: support).run()
        #expect(report.failures.isEmpty)
        #expect(report.imported > 0)
        for summary in try db.clipSummaries() {
            let video = summary.render(.video)
            print("IMPORTED|\(summary.song.artist)|\(summary.song.title)|start \(summary.clip.startSeconds)|len \(summary.clip.lengthSeconds)|\(video?.format ?? "-") \(video?.width ?? 0)x\(video?.height ?? 0)|renders \(summary.renders.count)|posts \(summary.posts.map { "\($0.platform)#\($0.part):\($0.status.rawValue)" })|source \(summary.source?.youtubeId ?? "-")|\(summary.postState)")
            #expect(video?.width == 1080)
        }
    }
}
