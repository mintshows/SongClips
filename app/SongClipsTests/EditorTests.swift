import Foundation
import Testing
@testable import SongClips

/// The editor window of a new clip (issue #70).
@Suite("Editor window") @MainActor
struct EditorTests {
    private func target(in database: AppDatabase, lyrics: String? = nil) throws -> ClipTarget {
        let song = try database.saveSong(Song(artist: "Artist", title: "Song", durationSeconds: 200))
        let source = try database.saveSource(Source(songId: song.id!, youtubeId: "abc", url: "https://youtu.be/abc", title: "Video"))
        if let lyrics { try database.saveLyrics(SongLyrics(songId: song.id!, editedText: lyrics)) }
        return ClipTarget(songId: song.id!, sourceId: source.id!, title: "Song", artist: "Artist")
    }

    private func readyClip(_ model: ClipModel) {
        model.prepareForTests(waveform: Waveform(levels: [Float](repeating: 0.5, count: 200), duration: 200))
    }

    /// A download that waits until it is cancelled. No network.
    private static let waitingDownload: ClipModel.Download = { _, _, _ in
        try await Task.sleep(for: .seconds(60))
        throw CancellationError()
    }

    private func waitForDownload(_ model: ClipModel) async {
        for _ in 0..<10_000 {
            if case .downloading = model.phase { return }
            await Task.yield()
        }
    }

    @Test func cancelDownloadStopsTheDownload() async throws {
        let database = try AppDatabase.inMemory()
        let model = ClipModel(target: try target(in: database), database: database, download: Self.waitingDownload)
        let prepare = Task { await model.prepare() }
        await waitForDownload(model)
        #expect(model.phase == .downloading(nil))

        model.cancelDownload()
        await prepare.value
        #expect(model.phase == .stopped)
    }

    @Test func aClosedWindowStopsTheDownloadWithoutTheStoppedState() async throws {
        let database = try AppDatabase.inMemory()
        let model = ClipModel(target: try target(in: database), database: database, download: Self.waitingDownload)
        let prepare = Task { await model.prepare() }
        await waitForDownload(model)

        prepare.cancel()
        await prepare.value
        #expect(model.phase == .loading("Loading…"))
    }

    @Test func eachNewClipOpensItsOwnWindow() {
        // openWindow brings an open window to the front when the value is the same.
        #expect(EditorRequest() != EditorRequest())
        #expect(EditorRequest(search: "Song") != EditorRequest(search: "Song"))
    }

    @Test func aDragOnTheLyricLaneMovesTheWholeLyricsAsOneUndoAction() throws {
        let database = try AppDatabase.inMemory()
        let target = try target(in: database)
        let model = ClipModel(target: target, database: database)
        readyClip(model)
        let undo = UndoManager()
        undo.groupsByEvent = false
        model.undoManager = undo

        undo.beginUndoGrouping()
        model.dragLyrics(to: 0.83)
        model.dragLyrics(to: 1.26)
        model.dragLyrics(to: 2.04)
        model.endLyricsDrag()
        undo.endUndoGrouping()

        #expect(model.lyricsOffset == 2.0, "On a tenth of a second")
        #expect(try database.source(id: target.sourceId)?.lyricsOffset == 2.0, "The library keeps the timing")
        #expect(undo.undoActionName == "Change Lyrics Timing")
        undo.undo()
        #expect(model.lyricsOffset == 0)
        #expect(try database.source(id: target.sourceId)?.lyricsOffset == 0)
        #expect(!undo.canUndo, "One drag is one undo action")
        undo.redo()
        #expect(model.lyricsOffset == 2.0)
    }

    @Test func theLyricsTimingStaysInItsRange() throws {
        let database = try AppDatabase.inMemory()
        let model = ClipModel(target: try target(in: database), database: database)
        readyClip(model)
        model.dragLyrics(to: 500)
        model.endLyricsDrag()
        #expect(model.lyricsOffset == ClipModel.lyricsOffsetRange.upperBound)
    }

    @Test func aDragAcrossTheLaneMovesTheLyricsByTheTimeUnderThePointer() {
        // A lane of 400 points for a song of 200 seconds: 2 points are 1 second.
        #expect(LyricLaneView.offset(from: 0, dragged: 20, width: 400, duration: 200) == 10)
        #expect(LyricLaneView.offset(from: 1.5, dragged: -3, width: 400, duration: 200) == 0)
        #expect(LyricLaneView.offset(from: 1, dragged: 50, width: 0, duration: 200) == 1, "No width, no change")
    }

    @Test func makeUsesThePartOfTheSongAndTheLyricsOfTheEditor() async throws {
        let database = try AppDatabase.inMemory()
        let target = try target(in: database, lyrics: "[00:10.00]Before\n[00:42.00]Inside\n[01:30.00]After")
        let session = EditorSession(target: target, database: database, lyricsClient: LRCLibClient(http: FakeHTTP([:])),
                                    style: ClipStyle(layout: .vinyl, lyrics: .karaoke))
        readyClip(session.clip)
        await session.loadLyrics()
        session.clip.setStart(40)
        session.clip.setLength(15)
        session.clip.dragLyrics(to: 1)
        session.clip.endLyricsDrag()

        // A line shows until the next line starts, so "Before" (11 s to 43 s) is in the clip too.
        #expect(session.clipLines.map(\.text) == ["Before", "Inside"])
        #expect(session.clipLines.last?.start == 3, "42 s + 1 s timing - 40 s start")

        let queue = RenderQueue(runner: FakeRenderEngine().run)
        let job = session.make(in: queue)
        #expect(job.draft.startSeconds == 40)
        #expect(job.draft.lengthSeconds == 15)
        #expect(job.lyrics.map(\.text) == ["Before", "Inside"])
        #expect(job.style.layout == .vinyl)
        queue.cancel(job)
    }
}

/// Make Clip says why it is not available (hill climb C8).
@Suite("Make Clip availability")
struct MakeBlockerTests {
    @Test func makeClipIsAvailableWhenTheAudioIsReady() {
        #expect(EditorView.makeBlocker(hasQueue: true, hasSession: true, isReady: true, showsResults: false) == nil)
    }

    @Test func eachBlockerHasItsReason() {
        #expect(EditorView.makeBlocker(hasQueue: false, hasSession: true, isReady: true, showsResults: false)
                == "The app cannot make clips now.")
        #expect(EditorView.makeBlocker(hasQueue: true, hasSession: false, isReady: false, showsResults: true)
                == "Find a song and choose its audio first.")
        #expect(EditorView.makeBlocker(hasQueue: true, hasSession: true, isReady: true, showsResults: true)
                == "Choose Use This Audio, or go back to the clip, first.")
        #expect(EditorView.makeBlocker(hasQueue: true, hasSession: true, isReady: false, showsResults: false)
                == "The song audio is not ready yet.")
    }
}

/// The inspector of the search step follows the selection (hill climb D3, S05).
@Suite("Search step inspector")
struct SearchStepInspectorTests {
    @Test func theInspectorFollowsTheSelection() {
        #expect(FindView.inspectorStep(hasSong: false, hasSource: false) == .noSong)
        #expect(FindView.inspectorStep(hasSong: true, hasSource: false) == .chooseSource)
        #expect(FindView.inspectorStep(hasSong: true, hasSource: true) == .useSource)
    }

    @Test func theSubtitleSaysTheStepUntilASongIsChosen() {
        #expect(EditorView.subtitle(artist: nil) == "Choose a song and an audio source")
        #expect(EditorView.subtitle(artist: "Oasis") == "Oasis", "The editor step keeps the artist")
    }

    @Test func theUseButtonSaysWhenTheAudioReplacesTheClipAudio() {
        #expect(FindView.useButtonTitle(hasClip: false) == "Use This Audio")
        #expect(FindView.useButtonTitle(hasClip: true) == "Use This Audio Instead")
    }

    @Test func returnSearchesNewTextAndOtherwiseUsesTheAudio() {
        #expect(FindView.returnUsesAudio(query: "wonderwall", searched: "wonderwall"))
        #expect(FindView.returnUsesAudio(query: " wonderwall ", searched: "wonderwall"), "Spaces do not count")
        #expect(FindView.returnUsesAudio(query: "", searched: "wonderwall"), "An empty field cannot search")
        #expect(!FindView.returnUsesAudio(query: "champagne", searched: "wonderwall"), "Return searches the new text")
        #expect(!FindView.returnUsesAudio(query: "wonderwall", searched: nil))
    }

    @Test func theSourceDetailsLeaveOutWhatIsMissing() {
        let full = SourceResult(youtubeId: "abc", url: "https://youtu.be/abc", title: "Video", channel: "Artist",
                                duration: 225, score: nil, best: true, badges: [])
        #expect(FindView.sourceDetails(full) == "Artist · 3:45")
        var noLength = full
        noLength.duration = nil
        #expect(FindView.sourceDetails(noLength) == "Artist", "No dot after the channel")
        var noChannel = full
        noChannel.channel = nil
        #expect(FindView.sourceDetails(noChannel) == "3:45")
    }
}
