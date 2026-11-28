import Foundation
import Testing
@testable import SongClips

/// The lyric lines on the Clip screen and the lyrics timing (issue #25).
@Suite("Lyric lines")
struct LyricLinesTests {
    private let lines = [
        LyricLine(time: 10, text: "One"),
        LyricLine(time: 14, text: "Two"),
        LyricLine(time: 18, text: ""),
        LyricLine(time: 30, text: "Three"),
    ]

    @Test func eachLineEndsWhereTheNextLineStarts() {
        let timed = lines.timed()
        #expect(timed.map(\.id) == [0, 1, 3], "Empty lines are not shown")
        #expect(timed.map(\.start) == [10, 14, 30])
        #expect(timed.map(\.end) == [14, 18, 30 + TimedLyric.lastLineSeconds], "An empty line ends the line before it")
        #expect(lines.timed(songEnd: 32).last?.end == 32)
    }

    @Test func theTimingMovesAllLines() {
        let later = lines.timed(offset: 1.5)
        #expect(later.map(\.start) == [11.5, 15.5, 31.5])
        #expect(later[1].end == 19.5)
        let earlier = lines.timed(offset: -12)
        #expect(earlier[0].start == 0, "A line never starts before the song")
    }

    @Test func aLineIsInTheClipWhenAPartOfItPlays() {
        let line = TimedLyric(id: 0, start: 10, end: 14, text: "One")
        #expect(line.overlaps(12, 40))
        #expect(line.overlaps(0, 11))
        #expect(!line.overlaps(14, 40))
        #expect(!line.overlaps(0, 10))
    }

    @Test func aLineFromBeforeTheClipSaysThatItContinues() {
        // The clip is 270 to 300 s (4:30.0). The line at 4:24.7 still shows at 4:30.0.
        let before = TimedLyric(id: 0, start: 264.7, end: 271, text: "Yeah I")
        #expect(LyricLinesView.continuesNote(before, start: 270, end: 300) == "Continues into the clip")
        let atStart = TimedLyric(id: 1, start: 270, end: 274, text: "On time")
        #expect(LyricLinesView.continuesNote(atStart, start: 270, end: 300) == nil)
        let ended = TimedLyric(id: 2, start: 260, end: 270, text: "Gone")
        #expect(LyricLinesView.continuesNote(ended, start: 270, end: 300) == nil, "It ends at the clip start")
        #expect(LyricLinesView.clipHeaderTitle(start: 270) == "In this clip · from 4:30.0")
    }

    @Test func theAfterClipHeaderIsOverTheFirstLineAfterTheClipEnd() {
        // The clip is 270 to 300 s. "Last" plays into the clip end; "Later" starts at the end.
        let timed = [
            TimedLyric(id: 0, start: 264.7, end: 271, text: "Before"),
            TimedLyric(id: 1, start: 271, end: 296, text: "Inside"),
            TimedLyric(id: 2, start: 296, end: 300, text: "Last"),
            TimedLyric(id: 3, start: 300, end: 304, text: "Later"),
            TimedLyric(id: 4, start: 304, end: 310, text: "Much later"),
        ]
        #expect(LyricLinesView.firstLineAfterClip(timed, end: 300) == 3)
        #expect(LyricLinesView.firstLineAfterClip(timed, end: 290) == 2, "A line that starts after the end")
        #expect(LyricLinesView.firstLineAfterClip(timed, end: 320) == nil, "No line after the clip")
        #expect(LyricLinesView.afterClipHeaderTitle == "After this clip")
    }

    @Test func theTimingLabelSaysTheDirection() {
        #expect(LyricLinesView.offsetLabel(0) == "On time")
        #expect(LyricLinesView.offsetLabel(1) == "1.0 s later")
        #expect(LyricLinesView.offsetLabel(-0.5) == "0.5 s earlier")
    }

    @Test func theEmptyLaneSaysTheResultFirst() {
        let none = SongLyrics(songId: 1, track: nil)
        #expect(LyricLaneView.emptyText(phase: .searching, lyrics: nil).result == "Looking for lyrics…")
        #expect(LyricLaneView.emptyText(phase: .searching, lyrics: nil).reason == nil)
        let missing = LyricLaneView.emptyText(phase: .done, lyrics: none)
        #expect(missing.result == "This clip renders without lyrics.")
        #expect(missing.reason == "LRCLIB has no synced lyrics for this song.")
        let plain = LyricLaneView.emptyText(phase: .done, lyrics: SongLyrics(songId: 1, editedText: "One\nTwo"))
        #expect(plain.result == "This clip renders without lyrics.")
        #expect(plain.reason == "These lyrics have no times.")
        #expect(LyricLaneView.emptyText(phase: .failed("No network"), lyrics: nil).reason == "No network")
    }

    @Test func narrowLaneBlocksShowWholeWordsOrNoText() {
        // 5 pt for each character. A block has 4 pt at each side of the text.
        let measure = { (text: String) in CGFloat(text.count * 5) }
        func label(_ text: String, _ width: CGFloat) -> String { LyricLaneView.blockLabel(text, width: width, measure: measure) }
        #expect(label("Why should I", 40) == "Why…", "No cut words such as \"Why sh…\"")
        #expect(label("Why should I", 28) == "Why…", "\"Why…\" needs 20 pt and 8 pt of space")
        #expect(label("Why should I", 27) == "", "The first word does not fit")
        #expect(label("Oh my dear", 48) == "Oh my…")
        #expect(label("I follow", 50) == "I follow", "The whole line fits")
        #expect(label("Oh", 18) == "Oh")
        #expect(label("Everybody", 50) == "", "One word that does not fit gives no text")
        #expect(label("Why should I follow you", 60) == "Why should I follow you", "60 pt and wider: the line, cut at the end")
        // The real font: a long word does not fit a narrow block, and a short one does.
        #expect(LyricLaneView.blockLabel("Everybody", width: 30) == "")
        #expect(LyricLaneView.blockLabel("Oh", width: 30) == "Oh")
    }

    @Test func theEmptyLaneHasTheLyricsButtonWithEachReason() {
        #expect(!LyricLaneView.showsLyricsButton(phase: .idle))
        #expect(!LyricLaneView.showsLyricsButton(phase: .searching))
        #expect(LyricLaneView.showsLyricsButton(phase: .done))
        #expect(LyricLaneView.showsLyricsButton(phase: .failed("No network")))
        // The button follows the reason, so each phase with the button has a reason.
        #expect(LyricLaneView.emptyText(phase: .done, lyrics: nil).reason != nil)
        #expect(LyricLaneView.emptyText(phase: .failed("No network"), lyrics: nil).reason != nil)
    }

    @Test func theEmptyLaneIsTallerForItsTwoLines() {
        #expect(LyricLaneView.height(isEmpty: false) == 34)
        #expect(LyricLaneView.height(isEmpty: true) > 34)
    }

    @Test @MainActor func theTimingStepIsInTheText() {
        #expect(LyricLinesView.stepText(ClipModel.lyricsStep) == "Each click moves the lyrics 0.5 s.")
    }

    @Test func theListCanScrollTheClipLinesToTheTop() {
        // All lines fit: no space, the list does not scroll.
        #expect(LyricLinesView.bottomSpace(contentHeight: 200, viewportHeight: 300, clipTop: 150) == 0)
        // The clip is early in the song: the list can scroll its first line to the top already.
        #expect(LyricLinesView.bottomSpace(contentHeight: 1000, viewportHeight: 300, clipTop: 100) == 0)
        // The clip is near the end: 200 points of lines from the clip down, so 100 points of space.
        #expect(LyricLinesView.bottomSpace(contentHeight: 1000, viewportHeight: 300, clipTop: 800) == 100)
        #expect(LyricLinesView.bottomSpace(contentHeight: 1000, viewportHeight: 300, clipTop: 799.5) == 100,
                "Rounded up, so the top row is never cut")
    }

    @Test func theNeutralLinesAndBarsAreDarkerInLightMode() {
        #expect(WaveformView.neutralOpacity(.dark) == 0.55, "Dark mode stays as it was")
        #expect(WaveformView.neutralOpacity(.light) > WaveformView.neutralOpacity(.dark))
        #expect(LyricLaneView.neutralOpacity(.dark) == 0.25, "Dark mode stays as it was")
        #expect(LyricLaneView.neutralOpacity(.light) > LyricLaneView.neutralOpacity(.dark))
    }

    @Test func theClipWindowHasGripsAndAHelpTag() {
        #expect(WaveformView.gripSize.width > 18 && WaveformView.gripSize.height > 5, "Larger than in round 3")
        #expect(WaveformView.showsGrips(windowWidth: 80))
        #expect(!WaveformView.showsGrips(windowWidth: WaveformView.gripSize.width), "No grip on a very narrow window")
        #expect(WaveformView.helpText.hasPrefix("Drag to move the clip."))
        #expect(!WaveformView.helpText.contains("edge"), "The length comes from the picker, not from a drag")
    }

    @Test func theLyricsButtonSaysAddWhenThereIsNoText() {
        #expect(LyricLinesView.editTitle(nil) == "Add Lyrics…")
        #expect(LyricLinesView.editTitle(SongLyrics(songId: 1, track: nil)) == "Add Lyrics…")
        #expect(LyricLinesView.editTitle(SongLyrics(songId: 1, editedText: "[00:01.00]One")) == "Edit Lyrics…")
    }

    private func source(in database: AppDatabase) throws -> (Song, Source) {
        let song = try database.saveSong(Song(artist: "Artist", title: "Song", durationSeconds: 200))
        let source = try database.saveSource(Source(songId: song.id!, youtubeId: "abc", url: "https://youtu.be/abc", title: "Video"))
        return (song, source)
    }

    @Test func theTimingIsKeptForTheSource() throws {
        let database = try AppDatabase.inMemory()
        let (song, source) = try source(in: database)
        try database.setLyricsOffset(sourceId: source.id!, seconds: 1.5)
        // The Find screen saves the source again when the user picks it again.
        try database.saveSource(Source(songId: song.id!, youtubeId: "abc", url: "https://youtu.be/abc", title: "Video"))
        #expect(try database.source(id: source.id!)?.lyricsOffset == 1.5)
    }

    @Test @MainActor func theClipModelSavesTheTiming() throws {
        let database = try AppDatabase.inMemory()
        let (song, source) = try source(in: database)
        let model = ClipModel(target: ClipTarget(songId: song.id!, sourceId: source.id!, title: "Song", artist: "Artist"),
                              database: database)
        model.nudgeLyrics(by: ClipModel.lyricsStep)
        model.nudgeLyrics(by: ClipModel.lyricsStep)
        model.nudgeLyrics(by: -0.2)
        #expect(model.lyricsOffset == 0.8)
        #expect(try database.source(id: source.id!)?.lyricsOffset == 0.8)
        model.setLyricsOffset(0)
        #expect(try database.source(id: source.id!)?.lyricsOffset == 0)
    }
}
