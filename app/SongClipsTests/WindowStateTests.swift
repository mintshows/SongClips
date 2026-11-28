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
        #expect(ClipDetailView.windowColumnWidth(videoAspectRatio: 1, maxVideoHeight: 420) == 420)
        #expect(ClipDetailView.windowColumnWidth(videoAspectRatio: 9 / 16, maxVideoHeight: 560) == 360,
                "A tall video does not make the details too narrow")
        #expect(ClipDetailView.windowColumnWidth(videoAspectRatio: 16 / 9, maxVideoHeight: 560) == 480,
                "A wide video does not make the column too wide")
    }

    @Test func theClipWindowControlsHaveTheWidthOfTheVideo() {
        // The default window (760 × 820): the preview is at most 422 points high.
        #expect(ClipDetailView.windowPreviewWidth(videoAspectRatio: 9 / 16, maxVideoHeight: 422) == 237)
        #expect(ClipDetailView.windowColumnWidth(videoAspectRatio: 9 / 16, maxVideoHeight: 422) == 360)
        #expect(ClipDetailView.windowPreviewWidth(videoAspectRatio: 1, maxVideoHeight: 422) == 422)
        // A wide video fills the widest column, so it is lower than the limit.
        #expect(ClipDetailView.windowPreviewWidth(videoAspectRatio: 16 / 9, maxVideoHeight: 560) == 480)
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

    @Test func theScrubberMapsTheTrackToTheTime() {
        // A track of 214 points with a 14 point thumb: the thumb center runs from 7 to 207.
        #expect(Scrubber.value(atX: 7, width: 214, thumbSize: 14, range: 0...30) == 0)
        #expect(Scrubber.value(atX: 107, width: 214, thumbSize: 14, range: 0...30) == 15)
        #expect(Scrubber.value(atX: 207, width: 214, thumbSize: 14, range: 0...30) == 30)
        #expect(Scrubber.value(atX: -40, width: 214, thumbSize: 14, range: 0...30) == 0, "A drag past the start gives the start")
        #expect(Scrubber.value(atX: 500, width: 214, thumbSize: 14, range: 0...30) == 30, "A drag past the end gives the end")
        #expect(Scrubber.value(atX: 10, width: 10, thumbSize: 14, range: 0...30) == 0, "A track with no room gives the start")

        #expect(Scrubber.fraction(of: 7.5, in: 0...30) == 0.25)
        #expect(Scrubber.fraction(of: 40, in: 0...30) == 1)
        #expect(Scrubber.fraction(of: .nan, in: 0...30) == 0)
    }

    @Test func theArrowKeysMoveTheScrubberOneSecond() {
        #expect(Scrubber.step(10, by: 1, in: 0...30) == 11)
        #expect(Scrubber.step(10, by: -1, in: 0...30) == 9)
        #expect(Scrubber.step(29.5, by: 1, in: 0...30) == 30, "The step stops at the end")
        #expect(Scrubber.step(0.5, by: -1, in: 0...30) == 0, "The step stops at the start")
        #expect(Scrubber.step(0, by: 1, in: 0...10) == 0.5, "A short clip moves in smaller steps")
    }
}
