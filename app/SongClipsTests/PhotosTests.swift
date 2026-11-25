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
