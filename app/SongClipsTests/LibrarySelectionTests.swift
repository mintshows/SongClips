import AppKit
import Foundation
import Testing
@testable import SongClips

/// Keyboard, multiple selection and drag out in the Library (issue #68).
@Suite("Library selection") @MainActor
struct LibrarySelectionTests {
    /// Seven clips, newest first: Alpha, Bravo, Charlie, Échelon, Echo, Foxtrot, Golf.
    private static let titles = ["Alpha", "Bravo", "Charlie", "Échelon", "Echo", "Foxtrot", "Golf"]

    private struct Library {
        let database: AppDatabase
        let model: LibraryModel
        let ids: [Int64]
        let observing: Task<Void, Never>
    }

    private func library() async throws -> Library {
        let database = try AppDatabase.inMemory()
        var ids: [Int64] = []
        for (index, title) in Self.titles.enumerated() {
            let song = try database.saveSong(Song(artist: "Artist", title: title))
            var clip = Clip(songId: song.id!, startSeconds: 0, lengthSeconds: 15)
            clip.createdAt = Date(timeIntervalSince1970: 10_000 - Double(index) * 60)
            ids.append(try database.insertClip(clip, renders: []).clip.id!)
        }
        let model = LibraryModel(database: database, filesRoot: FileManager.default.temporaryDirectory) {
            try? FileManager.default.removeItem(at: $0)
        }
        let observing = Task { await model.observe() }
        for _ in 0..<200 where model.summaries.count < ids.count {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(model.visibleIDs == ids)
        return Library(database: database, model: model, ids: ids, observing: observing)
    }

    // MARK: Click

    @Test func clicksSelectLikeFinder() async throws {
        let lib = try await library()
        defer { lib.observing.cancel() }
        let model = lib.model, ids = lib.ids

        model.click(ids[1])
        #expect(model.selection == [ids[1]])
        #expect(model.selectedClipID == ids[1])
        model.click(ids[4], extending: true)
        #expect(model.selection == Set(ids[1...4]), "⇧-click selects the range from the first click")
        #expect(model.selectedClipID == nil, "The detail panel shows one clip only")
        model.click(ids[0], extending: true)
        #expect(model.selection == Set(ids[0...1]), "The range starts again from the same anchor")
        model.click(ids[5], toggling: true)
        #expect(model.selection == Set([ids[0], ids[1], ids[5]]))
        model.click(ids[0], toggling: true)
        #expect(model.selection == Set([ids[1], ids[5]]), "⌘-click removes a selected clip")
        model.click(ids[3])
        #expect(model.selection == [ids[3]])
    }

    // MARK: Arrow keys

    @Test func arrowKeysMoveInTheGrid() async throws {
        let lib = try await library()
        defer { lib.observing.cancel() }
        let model = lib.model, ids = lib.ids

        model.move(.right, columns: 3)
        #expect(model.selection == [ids[0]], "With no selection, an arrow selects the first clip")
        model.move(.right, columns: 3)
        #expect(model.selection == [ids[1]])
        model.move(.down, columns: 3)
        #expect(model.selection == [ids[4]])
        model.move(.down, columns: 3)
        #expect(model.selection == [ids[6]], "Down from a row without a clip under it goes to the last clip")
        model.move(.down, columns: 3)
        #expect(model.selection == [ids[6]], "The last row stops")
        model.move(.up, columns: 3)
        #expect(model.selection == [ids[3]])
        model.move(.left, columns: 3)
        #expect(model.selection == [ids[2]])
        model.move(.right, columns: 3, extending: true)
        model.move(.right, columns: 3, extending: true)
        #expect(model.selection == Set(ids[2...4]), "⇧ and arrows grow the selection")
        model.move(.left, columns: 3)
        #expect(model.selection == [ids[3]])
    }

    @Test func theFirstUpArrowSelectsTheLastClip() async throws {
        let lib = try await library()
        defer { lib.observing.cancel() }
        lib.model.move(.up, columns: 4)
        #expect(lib.model.selection == [lib.ids[6]])
    }

    // MARK: Type to select

    @Test func typingSelectsByTitle() async throws {
        let lib = try await library()
        defer { lib.observing.cancel() }
        let model = lib.model, ids = lib.ids

        model.typeSelect("ch")
        #expect(model.selectedClipID == ids[2])
        model.typeSelect("ec")
        #expect(model.selectedClipID == ids[3], "Accents and capitals do not count: Échelon")
        model.typeSelect("eco")
        #expect(model.selectedClipID == ids[5], "No title starts with eco, so the next title in order: Foxtrot")
        model.typeSelect("zz")
        #expect(model.selectedClipID == ids[5], "Nothing after zz: the selection stays")
    }

    @Test func selectAllSelectsTheVisibleClips() async throws {
        let lib = try await library()
        defer { lib.observing.cancel() }
        lib.model.searchText = "o"
        lib.model.selectAll()
        #expect(lib.model.selection == Set(lib.model.visibleIDs))
        #expect(lib.model.selection.count == 5, "Bravo, Échelon, Echo, Foxtrot, Golf")
    }

    // MARK: Actions on more than one clip

    @Test func deleteManyIsOneUndo() async throws {
        let lib = try await library()
        defer { lib.observing.cancel() }
        let model = lib.model, ids = lib.ids
        let steps = UndoTests.Steps()
        model.undoManager = steps.manager

        model.click(ids[0])
        model.click(ids[2], extending: true)
        steps.step { model.delete(model.selectedSummaries) }
        #expect(steps.undoName == "Delete 3 Clips")
        #expect(model.notice?.text.hasPrefix("3 clips are deleted") == true)
        #expect(try lib.database.clipSummaries().count == 4)

        steps.manager.undo()
        #expect(try lib.database.clipSummaries().count == 7)
        #expect(model.selection == Set(ids[0...2]), "The clips come back selected")
        steps.manager.redo()
        #expect(try lib.database.clipSummaries().count == 4)
    }

    @Test func theMenuActionsKnowTheSelection() {
        #expect(LibraryModel.deleteName(count: 1) == "Delete Clip")
        #expect(LibraryModel.deleteName(count: 2) == "Delete 2 Clips")
    }

    @Test func deletedClipsLeaveTheSelection() async throws {
        let lib = try await library()
        defer { lib.observing.cancel() }
        lib.model.selectAll()
        try lib.database.deleteClip(id: lib.ids[0])
        for _ in 0..<200 where lib.model.summaries.count == 7 {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(lib.model.selection == Set(lib.ids.dropFirst()))
    }

    // MARK: Drag out

    @Test func theOptionDragFolderHasAllFilesUnderTheSongName() throws {
        let base = FileManager.default.temporaryDirectory.appending(path: "drag-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: base) }
        let clip = base.appending(path: "clip", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: clip, withIntermediateDirectories: true)
        try Data("v".utf8).write(to: clip.appending(path: "clip.mp4"))
        try Data("c".utf8).write(to: clip.appending(path: "cover.jpg"))

        let named = try ClipSharing.namedCopy(of: clip, name: "Artist – Song", in: base.appending(path: "out"))
        #expect(named.lastPathComponent == "Artist – Song")
        let files = try FileManager.default.contentsOfDirectory(atPath: named.path).sorted()
        #expect(files == ["clip.mp4", "cover.jpg"])
        let original = try FileManager.default.attributesOfItem(atPath: clip.appending(path: "clip.mp4").path)
        let link = try FileManager.default.attributesOfItem(atPath: named.appending(path: "clip.mp4").path)
        #expect(original[.systemFileNumber] as? Int == link[.systemFileNumber] as? Int, "A hard link, not a copy")
    }

    /// #193: a new drag removes the drag folders that are more than an hour old. The clip files
    /// stay, because the drag folders have hard links.
    @Test func oldDragFoldersAreRemoved() throws {
        let fm = FileManager.default
        let base = fm.temporaryDirectory.appending(path: "drag-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? fm.removeItem(at: base) }
        let clip = base.appending(path: "clip", directoryHint: .isDirectory)
        try fm.createDirectory(at: clip, withIntermediateDirectories: true)
        try Data("v".utf8).write(to: clip.appending(path: "clip.mp4"))
        let out = base.appending(path: "out", directoryHint: .isDirectory)

        let old = try ClipSharing.namedCopy(of: clip, name: "Old", in: out).deletingLastPathComponent()
        try fm.setAttributes([.creationDate: Date.now.addingTimeInterval(-2 * 3600)], ofItemAtPath: old.path)
        let recent = try ClipSharing.namedCopy(of: clip, name: "Recent", in: out).deletingLastPathComponent()
        let new = try ClipSharing.namedCopy(of: clip, name: "New", in: out).deletingLastPathComponent()

        #expect(!fm.fileExists(atPath: old.path))
        #expect(fm.fileExists(atPath: recent.path))
        #expect(fm.fileExists(atPath: new.path))
        #expect(fm.fileExists(atPath: clip.appending(path: "clip.mp4").path), "The clip stays")
    }

    @Test func theFolderNameHasNoSlashOrColon() {
        let summary = ClipSummary(clip: Clip(songId: 1, startSeconds: 0, lengthSeconds: 15),
                                  song: Song(artist: "AC/DC", title: "T.N.T: Live"), source: nil, renders: [], posts: [])
        #expect(ClipSharing.folderName(for: summary) == "AC-DC – T.N.T- Live")
    }
}
