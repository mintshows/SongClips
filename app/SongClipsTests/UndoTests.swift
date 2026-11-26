import Foundation
import Testing
@testable import SongClips

/// Undo and redo (issue #67). The models register the undo actions, so these tests use an
/// undo manager without a window.
@Suite("Undo and redo") @MainActor
struct UndoTests {
    /// An undo manager with one group for each step, as one event of the app makes.
    @MainActor final class Steps {
        let manager = UndoManager()

        init() { manager.groupsByEvent = false }

        func step(_ body: () -> Void) {
            manager.beginUndoGrouping()
            body()
            manager.endUndoGrouping()
        }

        func step(_ body: () async -> Void) async {
            manager.beginUndoGrouping()
            await body()
            manager.endUndoGrouping()
        }

        var undoName: String { manager.undoActionName }
        var redoName: String { manager.redoActionName }
    }

    private func songAndSource(in database: AppDatabase) throws -> (Song, Source) {
        let song = try database.saveSong(Song(artist: "Artist", title: "Song", durationSeconds: 200))
        let source = try database.saveSource(Source(songId: song.id!, youtubeId: "abc", url: "https://youtu.be/abc", title: "Video"))
        return (song, source)
    }

    private func clipModel(_ database: AppDatabase, _ steps: Steps) throws -> ClipModel {
        let (song, source) = try songAndSource(in: database)
        let model = ClipModel(target: ClipTarget(songId: song.id!, sourceId: source.id!, title: "Song", artist: "Artist"),
                              database: database)
        model.prepareForTests(waveform: Waveform(levels: [Float](repeating: 0.5, count: 200), duration: 200))
        model.undoManager = steps.manager
        return model
    }

    // MARK: Clip screen

    @Test func clipWindowChangesUndoAndRedo() throws {
        let steps = Steps()
        let model = try clipModel(try AppDatabase.inMemory(), steps)

        steps.step { model.setStart(40) }
        #expect(steps.undoName == "Move Clip")
        steps.step { model.setLength(15) }
        #expect(steps.undoName == "Change Length")
        steps.step { model.setFadeIn(false) }
        #expect(steps.undoName == "Fade In")

        steps.manager.undo()
        #expect(model.fadeIn)
        #expect(steps.redoName == "Fade In")
        steps.manager.undo()
        #expect(model.length == 30)
        steps.manager.undo()
        #expect(model.start == 0)
        #expect(!steps.manager.canUndo)

        steps.manager.redo()
        #expect(model.start == 40)
        steps.manager.redo()
        #expect(model.length == 15)
        #expect(steps.undoName == "Change Length")
    }

    @Test func oneDragIsOneUndoAction() throws {
        let steps = Steps()
        let model = try clipModel(try AppDatabase.inMemory(), steps)
        steps.step {
            model.drag(to: 10)
            model.drag(to: 20)
            model.drag(to: 33.33)
            model.endDrag()
        }
        #expect(model.start == 33.3)
        steps.manager.undo()
        #expect(model.start == 0)
        #expect(!steps.manager.canUndo, "The moves of the drag are one action")
    }

    @Test func aChangeThatDoesNothingIsNotRegistered() throws {
        let steps = Steps()
        let model = try clipModel(try AppDatabase.inMemory(), steps)
        steps.step { model.setStart(-5) }
        steps.step { model.setFadeOut(true) }
        #expect(steps.undoName.isEmpty, "Only empty groups")
    }

    @Test func theLoudestPartAndALyricLineUndo() throws {
        let steps = Steps()
        let model = try clipModel(try AppDatabase.inMemory(), steps)
        steps.step { model.startAtLyric(50) }
        #expect(model.start == 49.5, "The fade in starts before the line")
        #expect(steps.undoName == "Start at Lyric Line")
        steps.step { model.useLoudestPart() }
        #expect(steps.undoName == "Move to Loudest Part")
        steps.manager.undo()
        #expect(model.start == 49.5)
    }

    @Test func theLyricsTimingUndoesInTheLibrary() throws {
        let database = try AppDatabase.inMemory()
        let steps = Steps()
        let model = try clipModel(database, steps)
        steps.step { model.nudgeLyrics(by: ClipModel.lyricsStep) }
        steps.step { model.nudgeLyrics(by: ClipModel.lyricsStep) }
        #expect(steps.undoName == "Change Lyrics Timing")
        steps.manager.undo()
        #expect(model.lyricsOffset == 0.5)
        #expect(try database.source(id: model.target.sourceId)?.lyricsOffset == 0.5)
        steps.manager.undo()
        #expect(try database.source(id: model.target.sourceId)?.lyricsOffset == 0)
        steps.manager.redo()
        #expect(model.lyricsOffset == 0.5)
    }

    // MARK: Lyrics

    @Test func lyricsEditsAndLookUpUndo() async throws {
        let database = try AppDatabase.inMemory()
        let (song, _) = try songAndSource(in: database)
        let id = try #require(song.id)
        let http = FakeHTTP(["/api/get": [(200, #"{"id":7,"trackName":"Song","artistName":"Artist","albumName":null,"duration":200,"instrumental":false,"plainLyrics":"Hi","syncedLyrics":"[00:01.00]Hi"}"#)]])
        let model = LyricsModel(songId: id, database: database, client: LRCLibClient(http: http))
        let steps = Steps()
        model.undoManager = steps.manager

        await steps.step { await model.load(song: song) }
        #expect(steps.undoName.isEmpty, "The first lookup is not a change of the user")
        steps.step { model.save(editedText: "[00:02.00]Mine") }
        #expect(steps.undoName == "Edit Lyrics")
        await steps.step { await model.lookUp(song: song) }
        #expect(steps.undoName == "Look Up Lyrics")
        #expect(model.lyrics?.isEdited == false)

        steps.manager.undo()
        #expect(model.lyrics?.synced == "[00:02.00]Mine")
        #expect(try database.lyrics(songId: id)?.isEdited == true)
        steps.manager.undo()
        #expect(try database.lyrics(songId: id)?.synced == "[00:01.00]Hi")
        steps.manager.redo()
        #expect(try database.lyrics(songId: id)?.synced == "[00:02.00]Mine")
    }

    @Test func undoOfTheFirstLyricsRemovesThem() throws {
        let database = try AppDatabase.inMemory()
        let (song, _) = try songAndSource(in: database)
        let model = LyricsModel(songId: song.id!, database: database, client: LRCLibClient(http: FakeHTTP([:])))
        let steps = Steps()
        model.undoManager = steps.manager
        steps.step { model.save(editedText: "Typed") }
        steps.manager.undo()
        #expect(model.lyrics == nil)
        #expect(try database.lyrics(songId: song.id!) == nil)
    }

    // MARK: Style screen

    @Test func styleChangesUndoWithTheirNames() throws {
        let database = try AppDatabase.inMemory()
        let (song, source) = try songAndSource(in: database)
        let draft = ClipDraft(songId: song.id!, sourceId: source.id!, title: "Song", artist: "Artist",
                              startSeconds: 0, lengthSeconds: 15, fadeIn: 0, fadeOut: 0)
        let model = MakeModel(draft: draft, database: database, style: ClipStyle())
        let steps = Steps()
        model.undoManager = steps.manager

        steps.step { model.style.font = .serif }
        #expect(steps.undoName == "Change Font")
        steps.step { model.style.layout = .vinyl }
        #expect(steps.undoName == "Change Template")
        steps.step { model.style = ClipStyle(format: .square, layout: .typeOnly, font: .condensed) }
        #expect(steps.undoName == "Change Look")

        steps.manager.undo()
        #expect(model.style.layout == .vinyl)
        steps.manager.undo()
        steps.manager.undo()
        #expect(model.style == ClipStyle())
        #expect(!steps.manager.canUndo, "The undo does not register a second change")
        steps.manager.redo()
        #expect(model.style.font == .serif)
    }

    @Test func eachStyleSettingHasAName() {
        let base = ClipStyle()
        #expect(ClipStyle(format: .square).changeName(from: base) == "Change Format")
        #expect(ClipStyle(background: .gradient).changeName(from: base) == "Change Background")
        #expect(ClipStyle(artSize: .large).changeName(from: base) == "Change Art Size")
        #expect(ClipStyle(highlight: .coral).changeName(from: base) == "Change Highlight")
        #expect(ClipStyle(progressBar: true).changeName(from: base) == "Progress Bar")
        #expect(ClipStyle(lyrics: .karaoke).changeName(from: base) == "Change Lyrics Style")
        let image = ClipStyle(ownImage: OwnImage(path: "images/A.jpg", name: "a.png", use: .cover))
        #expect(image.changeName(from: base) == "Change Image")
        #expect(base.changeName(from: image) == "Remove Image")
    }

    @Test func makingTheClipRemovesTheStyleUndo() throws {
        let database = try AppDatabase.inMemory()
        let (song, source) = try songAndSource(in: database)
        let draft = ClipDraft(songId: song.id!, sourceId: source.id!, title: "Song", artist: "Artist",
                              startSeconds: 0, lengthSeconds: 15, fadeIn: 0, fadeOut: 0)
        let model = MakeModel(draft: draft, database: database, style: ClipStyle())
        let steps = Steps()
        model.undoManager = steps.manager
        steps.step { model.style.font = .serif }
        let engine = FakeRenderEngine()
        let queue = RenderQueue(runner: engine.run)
        let job = model.make(in: queue)
        queue.cancel(job)
        #expect(!steps.manager.canUndo)
    }

    // MARK: Templates

    @Test func templateChangesUndo() throws {
        let database = try AppDatabase.inMemory()
        let library = TemplateLibrary(database: database)
        let steps = Steps()
        library.undoManager = steps.manager

        steps.step { library.save(name: "Night", style: ClipStyle(layout: .vinyl)) }
        #expect(steps.undoName == "Save Template")
        steps.step { library.rename(library.templates[0], to: "Late") }
        #expect(steps.undoName == "Rename Template")
        steps.step { library.setDefault(library.templates[0]) }
        #expect(steps.undoName == "Set Default Template")
        steps.step { library.delete(library.templates[0]) }
        #expect(steps.undoName == "Delete Template")
        #expect(library.templates.isEmpty)

        steps.manager.undo()
        #expect(library.templates.map(\.name) == ["Late"])
        #expect(library.templates[0].isDefault)
        #expect(try database.defaultTemplate()?.name == "Late", "The template comes back with its ID and default")
        steps.manager.undo()
        #expect(try database.defaultTemplate() == nil)
        steps.manager.undo()
        #expect(library.templates.map(\.name) == ["Night"])
        steps.manager.undo()
        #expect(try database.templates().isEmpty)
        steps.manager.redo()
        #expect(library.templates.map(\.name) == ["Night"])
        #expect(library.templates[0].clipStyle.layout == .vinyl)
    }

    // MARK: Library

    @Test func aDeletedClipComesBackWithItsFilesAndPosts() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "undo-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: root) }
        let database = try AppDatabase.inMemory()
        let (song, source) = try songAndSource(in: database)
        var clip = Clip(songId: song.id!, sourceId: source.id!, startSeconds: 10, lengthSeconds: 15)
        clip.caption = "Links"
        let saved = try database.insertClip(clip, renders: [Render(clipId: 0, kind: .video, format: "9:16", path: "clips/\(clip.uuid)/clip.mp4")])
        let id = try #require(saved.clip.id)
        try database.markPosted(clipId: id, site: .bluesky, url: "https://example.com/post")
        let folder = root.appending(path: saved.clip.folderPath, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("video".utf8).write(to: folder.appending(path: "clip.mp4"))

        let model = LibraryModel(database: database, filesRoot: root) { try? FileManager.default.removeItem(at: $0) }
        let steps = Steps()
        model.undoManager = steps.manager
        let summary = try #require(try database.clipSummary(id: id))

        steps.step { model.delete(summary) }
        #expect(steps.undoName == "Delete Clip")
        #expect(try database.clipSummary(id: id) == nil)
        #expect(!FileManager.default.fileExists(atPath: folder.path))
        let held = LibraryModel.holdingFolder(in: root).appending(path: saved.clip.uuid)
        #expect(FileManager.default.fileExists(atPath: held.appending(path: "clip.mp4").path), "The files wait in the holding folder")
        #expect(model.notice?.text.contains("Undo") == true)

        steps.manager.undo()
        let back = try #require(try database.clipSummary(id: id))
        #expect(back.clip == summary.clip, "The clip comes back with the same ID")
        #expect(back.renders == summary.renders)
        #expect(back.posts == summary.posts)
        #expect(FileManager.default.fileExists(atPath: folder.appending(path: "clip.mp4").path))
        #expect(model.selectedClipID == id)

        steps.manager.redo()
        #expect(try database.clipSummary(id: id) == nil)
        #expect(FileManager.default.fileExists(atPath: held.path))
    }

    @Test func theHeldFilesGoWhenUndoIsNotPossible() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "undo-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: root) }
        let database = try AppDatabase.inMemory()
        let (song, _) = try songAndSource(in: database)
        let saved = try database.insertClip(Clip(songId: song.id!, startSeconds: 0, lengthSeconds: 15), renders: [])
        let folder = root.appending(path: saved.clip.folderPath, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        var discarded: [URL] = []
        let model = LibraryModel(database: database, filesRoot: root) { url in
            discarded.append(url)
            try? FileManager.default.removeItem(at: url)
        }
        let steps = Steps()
        model.undoManager = steps.manager
        let summary = try #require(try database.clipSummary(id: saved.clip.id!))
        steps.step { model.delete(summary) }
        let held = LibraryModel.holdingFolder(in: root).appending(path: saved.clip.uuid)
        #expect(FileManager.default.fileExists(atPath: held.path))

        model.removeUndoActions()
        #expect(!steps.manager.canUndo)
        #expect(discarded.map(\.lastPathComponent) == [saved.clip.uuid], "The files go to the Trash")
        #expect(!FileManager.default.fileExists(atPath: held.path))
    }
}
