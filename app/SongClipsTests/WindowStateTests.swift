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

    @Test func theClipWindowColumnHasTheWidthOfTheVideo() {
        #expect(ClipDetailView.windowColumnWidth(videoAspectRatio: 1, maxVideoHeight: 560) == 560)
        #expect(ClipDetailView.windowColumnWidth(videoAspectRatio: 9 / 16, maxVideoHeight: 560) == 320,
                "A tall video does not make the details too narrow")
        #expect(ClipDetailView.windowColumnWidth(videoAspectRatio: 16 / 9, maxVideoHeight: 560) == 680,
                "A wide video does not make the column too wide")
    }

    @Test func thePlayerControlsShowTheTimeAndTheEnd() {
        let middle = PlaybackPosition(seconds: 12.7, duration: 30)
        #expect(middle.elapsedText == "0:12")
        #expect(middle.durationText == "0:30")
        #expect(!middle.isAtEnd)
        #expect(middle.range == 0...30)

        #expect(PlaybackPosition(seconds: 29.95, duration: 30).isAtEnd, "Play starts again from the start")
        #expect(PlaybackPosition(seconds: 31, duration: 30).seconds == 30, "The position stays inside the video")
    }

    @Test func anUnknownLengthGivesAScrubberThatWorks() {
        let unknown = PlaybackPosition(seconds: .nan, duration: .nan)
        #expect(unknown.seconds == 0)
        #expect(unknown.duration == 0)
        #expect(!unknown.isAtEnd)
        #expect(unknown.range.upperBound > 0)
        #expect(unknown.elapsedText == "0:00")
    }
}
