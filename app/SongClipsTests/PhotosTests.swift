import Foundation
import Testing
@testable import SongClips

@Suite("Photos album")
struct PhotosTests {
    @Test func albumNameFallsBackToTheAppName() {
        #expect(PhotosSettings.normalizedAlbumName(nil) == AppInfo.name)
        #expect(PhotosSettings.normalizedAlbumName("   ") == AppInfo.name)
        #expect(PhotosSettings.normalizedAlbumName("  Song Clips ") == "Song Clips")
    }

    @Test func theRenameKeepsTheAlbumTheAppMadeBefore() {
        // Before issue #153 the app was SongClips, and so was its album.
        #expect(PhotosSettings.defaultAlbumName(savedAlbumName: "SongClips", appName: "Song Clips") == "SongClips")
        #expect(PhotosSettings.normalizedAlbumName(nil, savedAlbumName: "SongClips") == "SongClips")
        // A new person, or an album the app made with the new name, gets the app name.
        #expect(PhotosSettings.defaultAlbumName(savedAlbumName: nil, appName: "Song Clips") == "Song Clips")
        #expect(PhotosSettings.defaultAlbumName(savedAlbumName: "Song Clips", appName: "Song Clips") == "Song Clips")
        // An album name the person chose before does not become the default.
        #expect(PhotosSettings.defaultAlbumName(savedAlbumName: "Clips 2026", appName: "Song Clips") == "Song Clips")
        // The album name in the settings comes first.
        #expect(PhotosSettings.normalizedAlbumName("Clips 2026", savedAlbumName: "SongClips") == "Clips 2026")
    }

    @Test func theAlbumNameReadsTheSettingsAndTheSavedAlbum() throws {
        let name = "PhotosTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        #expect(PhotosSettings.albumName(in: defaults) == AppInfo.name)
        defaults.set("SongClips", forKey: PhotosSettings.albumIDNameKey)
        #expect(PhotosSettings.albumName(in: defaults) == "SongClips", "The album from before the rename")
        defaults.set("Road Trip", forKey: PhotosSettings.albumNameKey)
        #expect(PhotosSettings.albumName(in: defaults) == "Road Trip")
    }

    @Test func theDefaultAlbumIsAlsoFoundByItsOldTitle() {
        #expect(PhotosSettings.albumTitles(for: "Song Clips", appName: "Song Clips") == ["Song Clips", "SongClips"])
        #expect(PhotosSettings.albumTitles(for: "SongClips", appName: "Song Clips") == ["SongClips"])
        #expect(PhotosSettings.albumTitles(for: "Road Trip", appName: "Song Clips") == ["Road Trip"])
    }

    @Test func messagesNameTheAlbumOrExplainTheMissingAlbum() {
        #expect(PhotosSaver.Outcome.savedToAlbum("Song Clips").message == "Added to the “Song Clips” album in Photos.")
        #expect(PhotosSaver.Outcome.savedWithoutAlbum.message.contains("not to an album"))
        #expect(PhotosSaver.Outcome.savedWithoutAlbum.message.contains("System Settings"))
    }

    @Test func enabledByDefaultAndReadsTextValues() throws {
        let name = "PhotosTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        #expect(PhotosSettings.isEnabled(in: defaults))
        defaults.set("NO", forKey: PhotosSettings.enabledKey)   // the form a launch argument has
        #expect(!PhotosSettings.isEnabled(in: defaults))
        defaults.set(true, forKey: PhotosSettings.enabledKey)
        #expect(PhotosSettings.isEnabled(in: defaults))
    }
}
