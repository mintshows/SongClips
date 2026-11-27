import Foundation
import Testing
@testable import SongClips

/// The Library selects a clip that is done rendering (issue #89).
@Suite("New clip selection")
struct NewClipSelectionTests {
    typealias Job = NewClipSelection.Job
    let a = UUID(), b = UUID()

    @Test func theNewClipIsSelectedWhenTheSelectionDidNotChange() {
        var rule = NewClipSelection()
        #expect(rule.update(from: [], to: [Job(id: a, isActive: true)], selection: [7]) == nil)
        #expect(rule.update(from: [Job(id: a, isActive: true)], to: [Job(id: a, isActive: false, clipId: 42)],
                            selection: [7]) == 42)
        #expect(rule.count == 0)
    }

    @Test func aSelectionMadeWhileTheClipRendersStays() {
        var rule = NewClipSelection()
        _ = rule.update(from: [], to: [Job(id: a, isActive: true)], selection: [])
        #expect(rule.update(from: [Job(id: a, isActive: true)], to: [Job(id: a, isActive: false, clipId: 42)],
                            selection: [3]) == nil)
    }

    @Test func clipsThatRenderOneAfterTheOtherAreSelectedInTurn() {
        var rule = NewClipSelection()
        let both = [Job(id: a, isActive: true), Job(id: b, isActive: true)]
        _ = rule.update(from: [], to: both, selection: [])
        let firstDone = [Job(id: a, isActive: false, clipId: 1), Job(id: b, isActive: true)]
        #expect(rule.update(from: both, to: firstDone, selection: []) == 1)
        let bothDone = [Job(id: a, isActive: false, clipId: 1), Job(id: b, isActive: false, clipId: 2)]
        #expect(rule.update(from: firstDone, to: bothDone, selection: [1]) == 2)
    }

    @Test func afterTheUserSelectsAnotherClipTheNextClipIsNotSelected() {
        var rule = NewClipSelection()
        let both = [Job(id: a, isActive: true), Job(id: b, isActive: true)]
        _ = rule.update(from: [], to: both, selection: [])
        let firstDone = [Job(id: a, isActive: false, clipId: 1), Job(id: b, isActive: true)]
        #expect(rule.update(from: both, to: firstDone, selection: []) == 1)
        let bothDone = [Job(id: a, isActive: false, clipId: 1), Job(id: b, isActive: false, clipId: 2)]
        #expect(rule.update(from: firstDone, to: bothDone, selection: [9]) == nil)
    }

    @Test func aJobThatStartsAfterAnotherIsDoneUsesTheSelectionOfItsStart() {
        var rule = NewClipSelection()
        _ = rule.update(from: [], to: [Job(id: a, isActive: true)], selection: [])
        let aDone = [Job(id: a, isActive: false, clipId: 1)]
        #expect(rule.update(from: [Job(id: a, isActive: true)], to: aDone, selection: []) == 1)
        let bStarts = aDone + [Job(id: b, isActive: true)]
        _ = rule.update(from: aDone, to: bStarts, selection: [1])
        #expect(rule.update(from: bStarts, to: aDone + [Job(id: b, isActive: false, clipId: 2)], selection: [1]) == 2)
    }

    @Test func aFailedJobSelectsNothingAndATryAgainStartsAgain() {
        var rule = NewClipSelection()
        _ = rule.update(from: [], to: [Job(id: a, isActive: true)], selection: [5])
        #expect(rule.update(from: [Job(id: a, isActive: true)], to: [Job(id: a, isActive: false)], selection: [5]) == nil)
        #expect(rule.count == 0)
        // Try Again: the job is active again, with the selection of that time.
        _ = rule.update(from: [Job(id: a, isActive: false)], to: [Job(id: a, isActive: true)], selection: [6])
        #expect(rule.update(from: [Job(id: a, isActive: true)], to: [Job(id: a, isActive: false, clipId: 8)],
                            selection: [6]) == 8)
    }

    @Test func aDoneJobThatIsClearedSelectsNothingMore() {
        var rule = NewClipSelection()
        let done = [Job(id: a, isActive: false, clipId: 1)]
        #expect(rule.update(from: done, to: [], selection: []) == nil)
        #expect(rule.update(from: [], to: done, selection: []) == nil, "A job that was not seen to start selects nothing")
    }
}
