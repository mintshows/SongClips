import Foundation
import Testing
@testable import SongClips

/// The Library inspector shows only while a clip is selected.
@Suite("Library inspector") @MainActor
struct LibraryInspectorTests {
    private func model() throws -> LibraryModel {
        LibraryModel(database: try AppDatabase.inMemory(), filesRoot: FileManager.default.temporaryDirectory) {
            try? FileManager.default.removeItem(at: $0)
        }
    }

    private func isPresented(_ model: LibraryModel, libraryIsEmpty: Bool = false) -> Bool {
        LibraryInspector.isPresented(userShows: model.showsInspector, hasSelection: !model.selection.isEmpty,
                                     libraryIsEmpty: libraryIsEmpty)
    }

    @Test func theRuleNeedsASelectionAndClips() {
        #expect(LibraryInspector.isPresented(userShows: true, hasSelection: true, libraryIsEmpty: false))
        #expect(!LibraryInspector.isPresented(userShows: false, hasSelection: true, libraryIsEmpty: false))
        #expect(!LibraryInspector.isPresented(userShows: true, hasSelection: false, libraryIsEmpty: false))
        #expect(!LibraryInspector.isPresented(userShows: true, hasSelection: true, libraryIsEmpty: true))
        #expect(LibraryInspector.canToggle(hasSelection: true, libraryIsEmpty: false))
        #expect(!LibraryInspector.canToggle(hasSelection: false, libraryIsEmpty: false), "No selection: the button is off")
        #expect(!LibraryInspector.canToggle(hasSelection: true, libraryIsEmpty: true))
    }

    @Test func aSelectionThatStartsOpensTheInspector() {
        #expect(LibraryInspector.userShows(false, from: [], to: [1]))
        #expect(LibraryInspector.userShows(false, from: [], to: [1, 2]), "More than one clip counts too")
        #expect(!LibraryInspector.userShows(false, from: [1], to: [2]), "A closed inspector stays closed between clips")
        #expect(LibraryInspector.userShows(true, from: [1], to: [2]))
        #expect(!LibraryInspector.userShows(false, from: [1], to: []))
    }

    @Test func theInspectorFollowsTheSelection() throws {
        let model = try model()
        #expect(!isPresented(model), "Closed with no selection")

        model.selectedClipID = 1
        #expect(isPresented(model), "A selected clip opens it")

        model.showsInspector = false
        model.selectedClipID = 2
        #expect(!isPresented(model), "The user closed it: another clip keeps it closed")

        model.showsInspector = true
        model.selection = []
        #expect(!isPresented(model), "No selection closes it")

        model.showsInspector = false
        model.selection = [3]
        #expect(isPresented(model), "The next selection opens it again")
    }

    @Test func aNewClipThatGetsSelectedOpensTheInspector() throws {
        let model = try model()
        model.selectedClipID = 7
        model.showsInspector = false

        // The clip renders while clip 7 is selected and the inspector is closed.
        var rule = NewClipSelection()
        let job = UUID()
        _ = rule.update(from: [], to: [.init(id: job, isActive: true)], selection: model.selection)
        let chosen = rule.update(from: [.init(id: job, isActive: true)],
                                 to: [.init(id: job, isActive: false, clipId: 42)], selection: model.selection)
        let id = try #require(chosen)
        model.reveal(id)
        #expect(model.selection == [42])
        #expect(isPresented(model))
    }
}
