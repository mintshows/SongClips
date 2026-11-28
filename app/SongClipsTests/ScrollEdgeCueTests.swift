import Foundation
import Testing
@testable import SongClips

/// The fade at the bottom edge of a scroll view shows while the content continues below.
@Suite("Scroll edge cue")
struct ScrollEdgeCueTests {
    @Test func contentCutAtTheBottomContinues() {
        // A 700-point pane at the top of 1000 points of content: 300 points are below.
        #expect(ScrollEdgeCue.continuesBelow(contentHeight: 1000, visibleMaxY: 700))
        // Scrolled part of the way.
        #expect(ScrollEdgeCue.continuesBelow(contentHeight: 1000, visibleMaxY: 950))
    }

    @Test func atTheEndTheFadeGoesAway() {
        #expect(!ScrollEdgeCue.continuesBelow(contentHeight: 1000, visibleMaxY: 1000))
        // A rounding difference at the end does not keep the fade.
        #expect(!ScrollEdgeCue.continuesBelow(contentHeight: 1000, visibleMaxY: 999.5))
        // An elastic scroll past the end.
        #expect(!ScrollEdgeCue.continuesBelow(contentHeight: 1000, visibleMaxY: 1040))
    }

    @Test func contentThatFitsDoesNotContinue() {
        #expect(!ScrollEdgeCue.continuesBelow(contentHeight: 500, visibleMaxY: 700))
        // Before the first layout, the content has no height.
        #expect(!ScrollEdgeCue.continuesBelow(contentHeight: 0, visibleMaxY: 0))
    }

    @Test func theBottomInsetIsPartOfTheScrollRange() {
        // At the end of the content, but the inset of 20 points is still below.
        #expect(ScrollEdgeCue.continuesBelow(contentHeight: 1000, bottomInset: 20, visibleMaxY: 1000))
        #expect(!ScrollEdgeCue.continuesBelow(contentHeight: 1000, bottomInset: 20, visibleMaxY: 1020))
    }
}
