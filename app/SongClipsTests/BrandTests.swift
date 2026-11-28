import AppKit
import Testing
@testable import SongClips

/// The accent color has one source, the AccentColor color set, so it is easy to change.
struct BrandTests {
    @Test func theAccentColorComesFromTheColorSet() {
        #expect(Bundle.main.object(forInfoDictionaryKey: "NSAccentColorName") as? String == "AccentColor")
        #expect(NSColor(named: "AccentColor") != nil)
    }
}
