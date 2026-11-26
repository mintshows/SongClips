import Foundation
import Testing
@testable import SongClips

@Suite("Make the clip")
struct MakeTests {
    private let song = Song(id: 7, artist: "Radiohead", title: "Weird Fishes/Arpeggi", album: "In Rainbows")
    private let source = Source(id: 3, songId: 7, youtubeId: "V_Ydoe4Q-Gg",
                                url: "https://www.youtube.com/watch?v=V_Ydoe4Q-Gg", title: "Weird Fishes")

    private func request(format: ClipFormat = .vertical, fades: Bool = true, audio: Bool = true,
                         folder: URL = URL(filePath: "/Library/clips/ABC")) -> MakeClipRequest {
        MakeClipRequest(song: song, source: source, startSeconds: 270, lengthSeconds: 30,
                        fadeIn: fades ? 0.5 : 0, fadeOut: fades ? 1.5 : 0, style: ClipStyle(format: format),
                        audioFile: audio ? URL(filePath: "/cache/audio/V_Ydoe4Q-Gg.m4a") : nil,
                        outputFolder: folder)
    }

    @Test func recordsUseLibraryPathsAndFileSizes() throws {
        let support = FileManager.default.temporaryDirectory.appending(path: "make-\(UUID().uuidString)")
        let folder = support.appending(path: "clips/ABC")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: support) }
        let video = folder.appending(path: "Radiohead - Weird Fishes (4m30s).mp4")
        let cover = folder.appending(path: "Radiohead - Weird Fishes (4m30s).jpg")
        let links = folder.appending(path: "Radiohead - Weird Fishes (4m30s).txt")
        try Data(count: 1000).write(to: video)
        try Data(count: 200).write(to: cover)
        try Data(count: 50).write(to: links)

        let result = MakeClipResult(output: video.path, cover: cover.path, shareText: "links", seconds: 29.9)
        let made = MadeClip.records(for: request(format: .square, folder: folder), clipUUID: "ABC",
                                    result: result, supportFolder: support)

        #expect(made.clip.uuid == "ABC")
        #expect(made.clip.songId == 7)
        #expect(made.clip.sourceId == 3)
        #expect(made.clip.lengthSeconds == 29.9)
        #expect(made.clip.fadeOut == 1.5)
        #expect(made.clip.caption == "links")
        #expect(ClipStyle(json: made.clip.look) == ClipStyle(format: .square), "The look keeps the whole style")
        #expect(made.renders.map(\.kind) == [.video, .cover, .links])
        let videoRender = made.renders[0]
        #expect(videoRender.path == "clips/ABC/Radiohead - Weird Fishes (4m30s).mp4")
        #expect(videoRender.format == "1:1")
        #expect(videoRender.width == 1080 && videoRender.height == 1080)
        #expect(videoRender.bytes == 1000)
        #expect(made.renders[1].format == nil)
        #expect(made.renders[1].bytes == 200)
    }

    @Test func recordsSkipTheLinksFileWithoutLinks() throws {
        let support = URL(filePath: "/support")
        let result = MakeClipResult(output: "/support/clips/ABC/a.mp4", cover: "/elsewhere/a.jpg")
        let made = MadeClip.records(for: request(), clipUUID: "ABC", result: result,
                                    supportFolder: support, fileSize: { _ in 10 })
        // The cover is outside the library, so it is not recorded.
        #expect(made.renders.map(\.kind) == [.video])
        #expect(made.clip.caption == nil)
        #expect(made.clip.lengthSeconds == 30)
    }

    @Test func libraryPathNeedsTheSupportFolder() {
        let support = URL(filePath: "/Users/me/Library/Application Support/app")
        #expect(MadeClip.libraryPath(for: URL(filePath: "/Users/me/Library/Application Support/app/clips/A/x.mp4"),
                                     in: support) == "clips/A/x.mp4")
        #expect(MadeClip.libraryPath(for: URL(filePath: "/Users/me/Library/Application Support/application/x.mp4"),
                                     in: support) == nil)
    }

    @Test func insertClipWithRendersSavesBothTogether() throws {
        let db = try AppDatabase.inMemory()
        let savedSong = try db.saveSong(Song(artist: "Radiohead", title: "Reckoner"))
        let clip = Clip(songId: savedSong.id!, startSeconds: 60, lengthSeconds: 30)
        let renders = [Render(clipId: 0, kind: .video, format: "9:16", path: "clips/X/a.mp4"),
                       Render(clipId: 0, kind: .cover, path: "clips/X/a.jpg")]
        let saved = try db.insertClip(clip, renders: renders)
        #expect(saved.renders.allSatisfy { $0.clipId == saved.clip.id })
        let summaries = try db.clipSummaries()
        #expect(summaries.count == 1)
        #expect(summaries[0].render(.video, format: "9:16")?.path == "clips/X/a.mp4")
        #expect(summaries[0].render(.cover) != nil)
    }

    @Test func stepsMoveForward() {
        let fractions = MakeStep.allCases.map(\.fraction)
        #expect(fractions.first == 0)
        #expect(fractions.last == 1)
        #expect(fractions == fractions.sorted())
        #expect(MakeStep(rawValue: "render") == .render)
        #expect(MakeStep(rawValue: "search") == nil)
    }
}
