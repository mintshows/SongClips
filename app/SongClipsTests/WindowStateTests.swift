import Testing
@testable import SongClips

/// State restoration and clip windows (issue #72).
@Suite("Window state")
struct WindowStateTests {
    @Test func everySidebarPlaceComesBackFromItsSavedText() {
        let places: [SidebarItem] = [.newClip, .browser]
            + (LibraryFilter.postStates + LibraryFilter.formats).map(SidebarItem.library)
        for place in places {
            #expect(SidebarItem(storageKey: place.storageKey) == place, "\(place.storageKey)")
        }
        #expect(Set(places.map(\.storageKey)).count == places.count, "Each place has its own text")
        #expect(SidebarItem.library(.format(.vertical)).storageKey == "library:format:9:16")
    }

    @Test func unknownSavedTextGivesNoPlace() {
        #expect(SidebarItem(storageKey: "") == nil)
        #expect(SidebarItem(storageKey: "library:format:3:2") == nil)
    }

    @Test func theClipWindowHasItsOwnShortcut() {
        #expect(AppShortcut.openClipWindow.shortcut == .init(.downArrow, modifiers: .command), "As Open in Finder")
    }
}
