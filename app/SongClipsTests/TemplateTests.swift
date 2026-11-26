import Foundation
import Testing
@testable import SongClips

/// Saved templates (issue #22).
@Suite("Saved templates")
struct TemplateTests {
    private let vinyl = ClipStyle(format: .square, layout: .vinyl, background: .gradient, font: .condensed, highlight: .coral,
                                  progressBar: true, ownImage: OwnImage(path: "images/A.jpg", name: "a.png", use: .cover))

    @Test func aTemplateIsSavedAndReadByName() throws {
        let database = try AppDatabase.inMemory()
        try database.saveTemplate(name: "  Friday picks ", style: vinyl)
        try database.saveTemplate(name: "alpha", style: ClipStyle())
        let templates = try database.templates()
        #expect(templates.map(\.name) == ["alpha", "Friday picks"], "Sorted by name, without spaces at the ends")
        #expect(templates[1].clipStyle == vinyl, "The template keeps the whole look, with the image")
    }

    @Test func theSameNameReplacesTheLook() throws {
        let database = try AppDatabase.inMemory()
        let first = try database.saveTemplate(name: "Mine", style: ClipStyle())
        let second = try database.saveTemplate(name: "Mine", style: vinyl)
        #expect(first.id == second.id)
        #expect(try database.templates().count == 1)
        #expect(try database.templates()[0].clipStyle == vinyl)
    }

    @Test func aTemplateKeepsTheFormatOfTheClip() throws {
        let template = SavedTemplate(name: "T", style: vinyl.json)
        let current = ClipStyle(format: .landscape)
        let applied = template.applied(to: current)
        #expect(applied.format == .landscape)
        #expect(applied.layout == .vinyl && applied.font == .condensed && applied.ownImage == vinyl.ownImage)
        #expect(template.matches(applied))
        #expect(!template.matches(current))
    }

    @Test func onlyOneTemplateIsTheDefault() throws {
        let database = try AppDatabase.inMemory()
        let a = try database.saveTemplate(name: "A", style: ClipStyle())
        let b = try database.saveTemplate(name: "B", style: vinyl)
        #expect(try database.defaultTemplate() == nil)
        try database.setDefaultTemplate(id: a.id)
        try database.setDefaultTemplate(id: b.id)
        #expect(try database.defaultTemplate()?.name == "B")
        #expect(try database.templates().filter(\.isDefault).count == 1)
        try database.setDefaultTemplate(id: nil)
        #expect(try database.defaultTemplate() == nil)
    }

    @Test func renameAndDelete() throws {
        let database = try AppDatabase.inMemory()
        let a = try #require(try database.saveTemplate(name: "A", style: ClipStyle()).id)
        try database.renameTemplate(id: a, to: " Night look ")
        #expect(try database.templates().map(\.name) == ["Night look"])
        try database.deleteTemplate(id: a)
        #expect(try database.templates().isEmpty)
    }

    @Test func newClipsStartWithTheDefaultTemplateInTheLastFormat() throws {
        let database = try AppDatabase.inMemory()
        let defaults = try #require(UserDefaults(suiteName: "TemplateTests-\(UUID().uuidString)"))
        ClipStyleDefaults.save(ClipStyle(format: .portrait, layout: .typeOnly), in: defaults)
        #expect(TemplateLibrary.newClipStyle(database: database, defaults: defaults)
                == ClipStyle(format: .portrait, layout: .typeOnly), "Without a default, the style of the last clip")

        let template = try database.saveTemplate(name: "Vinyl", style: vinyl)
        try database.setDefaultTemplate(id: template.id)
        var expected = vinyl
        expected.format = .portrait
        #expect(TemplateLibrary.newClipStyle(database: database, defaults: defaults) == expected)
    }

    @MainActor @Test func theLibraryTreatsCapitalsAsTheSameName() throws {
        let database = try AppDatabase.inMemory()
        let library = TemplateLibrary(database: database)
        library.save(name: "night", style: ClipStyle())
        #expect(library.hasTemplate(named: " NIGHT "))
        library.save(name: "Night", style: vinyl)
        #expect(library.templates.map(\.name) == ["Night"])
        #expect(library.templates[0].clipStyle == vinyl)

        library.save(name: "Day", style: ClipStyle())
        library.rename(library.templates[0], to: "night")
        #expect(library.errorMessage != nil, "Two templates cannot have the same name")
        #expect(library.templates.map(\.name) == ["Day", "Night"])

        library.setDefault(library.templates[1])
        #expect(library.templates[1].isDefault)
        library.delete(library.templates[1])
        #expect(library.templates.map(\.name) == ["Day"])
    }
}
