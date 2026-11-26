import Testing
@testable import SongClips

/// State restoration and clip windows (issue #72).
@Suite("Window state")
struct WindowStateTests {
    @Test func everySidebarPlaceComesBackFromItsSavedText() {
        let places: [SidebarItem] = [.browser]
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
        // The sidebar of an earlier version had New Clip. Now a new clip has its own window (issue #70).
        #expect(SidebarItem(storageKey: "newClip") == nil)
    }

    @Test func theSidebarPlacesHaveTheFirstNumberShortcuts() {
        #expect(AppShortcut.showLibrary.shortcut == .init("1", modifiers: .command))
        #expect(AppShortcut.showBrowser.shortcut == .init("2", modifiers: .command))
    }

    @Test func theClipWindowHasItsOwnShortcut() {
        #expect(AppShortcut.openClipWindow.shortcut == .init(.downArrow, modifiers: .command), "As Open in Finder")
    }
}
