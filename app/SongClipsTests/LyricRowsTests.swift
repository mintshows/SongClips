import Foundation
import Testing
@testable import SongClips

/// The Lines editor of the Lyrics sheet: LRC text to rows and back (S10).
@Suite("Lyric rows")
struct LyricRowsTests {
    private func cells(_ rows: LyricRows) -> [String] { rows.rows.map { "\($0.time)|\($0.text)" } }

    @Test func textBecomesRowsAndComesBackAsItWas() {
        let text = """
        [ar:Some Artist]
        [offset:+500]
        [00:12.50] First line
        [00:15.3]Second   line
        [00:20.00]

        Not a timed line
        [1:02:03]Three-part time
        """
        let rows = LyricRows(text: text)
        #expect(rows.tags == ["[ar:Some Artist]", "[offset:+500]"])
        #expect(cells(rows) == ["0:12.50|First line", "0:15.30|Second   line", "0:20.00|", "|", "|Not a timed line",
                                "1:02.03|Three-part time"])
        #expect(rows.text == text, "Rows without changes give the same text")
        #expect(LRC.parse(rows.text) == LRC.parse(text))
    }

    @Test func changedRowsAreWrittenAsLRC() {
        var rows = LyricRows(text: "[00:12.50] First line\nNo time")
        rows.rows[0].text = "First line, changed"
        rows.rows[1].time = "1:42.5"
        #expect(rows.text == "[00:12.50]First line, changed\n[01:42.50]No time")
        rows.rows[1].time = ""
        #expect(rows.text == "[00:12.50]First line, changed\nNo time")
    }

    @Test func aLineWithTwoTimesGivesTwoRows() {
        let rows = LyricRows(text: "[00:20.05][01:30.00]Chorus")
        #expect(cells(rows) == ["0:20.05|Chorus", "1:30.00|Chorus"])
        #expect(rows.text == "[00:20.05]Chorus\n[01:30.00]Chorus")
        #expect(LRC.parse(rows.text) == LRC.parse("[00:20.05][01:30.00]Chorus"))
    }

    @Test func tagsInTheMiddleMoveToTheStart() {
        let text = "[00:01.00]A\n[offset:-250]\n[00:02.00]B"
        let rows = LyricRows(text: text)
        #expect(rows.tags == ["[offset:-250]"])
        #expect(rows.text == "[offset:-250]\n[00:01.00]A\n[00:02.00]B")
        #expect(LRC.parse(rows.text) == LRC.parse(text), "The offset moves all lines, wherever it is")
    }

    @Test func linesInBracketsThatAreNotTagsAreRows() {
        let rows = LyricRows(text: "[Chorus]\n[Verse 1: Someone]\n[x2]")
        #expect(rows.tags.isEmpty)
        #expect(cells(rows) == ["|[Chorus]", "|[Verse 1: Someone]", "|[x2]"])
        #expect(rows.firstUnreadableRow == nil)
    }

    @Test func emptyLinesAtTheStartAndEndAreRemoved() {
        let rows = LyricRows(text: "\n\n[00:01.00]A\n\n[00:02.00]B\n\n")
        #expect(cells(rows) == ["0:01.00|A", "|", "0:02.00|B"])
        #expect(rows.text == "[00:01.00]A\n\n[00:02.00]B")
        #expect(LyricRows(text: "").rows.isEmpty)
        #expect(LyricRows(text: "").text == "")
    }

    @Test func plainLyricsComeBackAsTheyWere() {
        let text = "First line\n  Indented line\n\nAfter an empty line"
        let rows = LyricRows(text: text)
        #expect(rows.rows.allSatisfy { $0.time.isEmpty })
        #expect(rows.text == text)
    }

    @Test func aTimeTheAppCannotReadIsMarked() {
        var rows = LyricRows(text: "[00:01.00]A\n[01:75.00]B")
        #expect(cells(rows) == ["0:01.00|A", "01:75.00|B"])
        #expect(rows.rows[1].hasUnreadableTime)
        #expect(rows.firstUnreadableRow == 2)
        #expect(rows.text == "[00:01.00]A\n[01:75.00]B", "The time stays in the text")

        rows.rows[0].time = "soon"
        #expect(rows.firstUnreadableRow == 1)
        #expect(rows.text.hasPrefix("[soon]A"))
        rows.rows[0].time = "  "
        rows.rows[1].time = "[1:15]"
        #expect(rows.firstUnreadableRow == nil)
        #expect(rows.text == "A\n[01:15.00]B")
    }

    @Test func timesAreReadAsLRCReadsThem() {
        #expect(LyricRows.seconds("1:42.50") == 102.5)
        #expect(LyricRows.seconds("01:42.5") == 102.5)
        #expect(LyricRows.seconds("[01:42.50]") == 102.5)
        #expect(LyricRows.seconds("1:02:03") == 62.03)
        #expect(LyricRows.seconds("1:42") == 102)
        #expect(LyricRows.seconds("1:60") == nil)
        #expect(LyricRows.seconds("102.5") == nil)
        #expect(LyricRows.seconds("") == nil)
        #expect(LyricRows.fieldTime(102.5) == "1:42.50")
        #expect(LyricRows.fieldTime(3.456) == "0:03.46")
    }

    @Test func textModeFindsTimesTheAppCannotRead() {
        let text = "[ar:Artist]\n[00:01.00]A\n[01:75.00]B\n[Chorus]\n[00:02.00][1:99]C"
        #expect(LyricRows.unreadableTimeLines(in: text) == [3, 5])
        #expect(LyricRows.unreadableTimeLines(in: "[00:01.00]A\nPlain") == [])
    }

    @Test func anEmptyEndLineDoesNotCountForTheTimeOrder() {
        // LRCLIB data: the empty line that ends the song comes before the time of the last line.
        let rows = LyricRows(text: "[04:55.60]Hit the bottom\n[05:02.10]Escape\n[05:01.65] ")
        #expect(rows.isInTimeOrder)
        #expect(!LyricRows(text: "[05:02.10]Escape\n[05:01.65]Late line").isInTimeOrder)
    }

    @Test func theLinesEditorLoadsLRCLIBRowsInTimeOrder() {
        // LRCLIB data for the test song: the empty end line comes after the time of the last line.
        let text = "[ar:Artist]\n[04:55.60]Hit the bottom\nNo time\n[05:02.05]Escape\n[05:01.65]"
        let rows = LyricRows.timeOrdered(text: text)
        #expect(cells(rows) == ["4:55.60|Hit the bottom", "|No time", "5:01.65|", "5:02.05|Escape"],
                "A row without a time stays after the timed row above it")
        #expect(rows.tags == ["[ar:Artist]"])
        #expect(rows.text == "[ar:Artist]\n[04:55.60]Hit the bottom\nNo time\n[05:01.65]\n[05:02.05]Escape",
                "Rows keep their text lines")
        #expect(LRC.parse(rows.text) == LRC.parse(text))

        // Rows in time order keep their order. Rows with the same time keep the order of the text.
        let inOrder = "Intro\n[00:01.00]A\n[00:01.00]B\n[00:02.00]C"
        #expect(LyricRows.timeOrdered(text: inOrder).text == inOrder)
    }

    @Test @MainActor func sortingRowsWhenTheyLoadIsNotAChange() {
        let saved = "[04:55.60]Hit the bottom\n[05:02.05]Escape\n[05:01.65]"
        let loaded = LyricRows.timeOrdered(text: saved).text
        #expect(loaded != saved)
        #expect(LyricsSheet.isUnchanged(loaded, saved: saved), "Save stays off after the load sort")
        #expect(LyricsSheet.isUnchanged(saved, saved: saved))
        var edited = LyricRows.timeOrdered(text: saved)
        edited.rows[2].text = "Escape!"
        #expect(!LyricsSheet.isUnchanged(edited.text, saved: saved))

        var fromLRCLIB = SongLyrics(songId: 1, track: nil)
        fromLRCLIB.synced = saved
        #expect(LyricsSheet.lookUpWarning(text: loaded, saved: fromLRCLIB) == nil)
    }

    @Test func unsortedRowsKeepTheirOrderUntilSorted() {
        var rows = LyricRows(text: "Intro note\n[00:30.00]C\nAfter C\n[00:10.00]A\n[00:20.00]B")
        #expect(!rows.isInTimeOrder)
        #expect(rows.text == "Intro note\n[00:30.00]C\nAfter C\n[00:10.00]A\n[00:20.00]B")
        rows.sortByTime()
        #expect(cells(rows) == ["|Intro note", "0:10.00|A", "0:20.00|B", "0:30.00|C", "|After C"])
        #expect(rows.isInTimeOrder)
        #expect(LRC.parse(rows.text) == LRC.parse("[00:10.00]A\n[00:20.00]B\n[00:30.00]C"))

        var empty = LyricRows()
        empty.sortByTime()
        #expect(empty.rows.isEmpty)
    }

    @Test func rowsAreAddedAfterTheSelectionAndDeleted() throws {
        var rows = LyricRows(text: "[00:01.00]A\n[00:02.00]B\n[00:03.00]C")
        let a = rows.rows[0].id, b = rows.rows[1].id, c = rows.rows[2].id
        let new = rows.addRow(after: a)
        #expect(rows.rows.map(\.id) == [a, new, b, c])
        let end = rows.addRow(after: nil)
        #expect(rows.rows.last?.id == end)
        #expect(rows.text == "[00:01.00]A\n\n[00:02.00]B\n[00:03.00]C\n")

        #expect(rows.deleteRows([new, b]) == c, "The selection goes to the next row")
        #expect(rows.deleteRows([end]) == c, "After the last row, the selection goes to the row above")
        #expect(rows.text == "[00:01.00]A\n[00:03.00]C")
        #expect(rows.deleteRows([]) == nil)
    }

    @Test func aRoundTripThroughBothModesKeepsTheLyrics() {
        let text = "[ti:Song]\n[00:05.00]One\n[00:09.00]\n\nNo time\n[00:07.00]Two, out of order"
        let once = LyricRows(text: text).text
        #expect(once == text)
        #expect(LyricRows(text: once).text == text)
        #expect(LRC.parse(once) == LRC.parse(text))
    }
}

/// The rows of the Lines editor that play in the clip: marked, and the sheet opens at the first (round 5, D1).
@Suite("Lyric rows in the clip")
struct LyricRowsClipTests {
    /// The texts of the rows in the clip from 4:30 to 5:00, in the order of the rows.
    private func inClip(_ rows: LyricRows, start: Double = 270, end: Double = 300, offset: Double = 0,
                        songEnd: Double? = nil) -> [String] {
        let ids = rows.clipRows(start: start, end: end, offset: offset, songEnd: songEnd)
        return rows.rows.filter { ids.contains($0.id) }.map { $0.text.isEmpty ? "(\($0.time))" : $0.text }
    }

    private let song = LyricRows(text: """
    [03:50.00]Far before
    [04:20.00]Before the clip
    [04:26.00]Continues into the clip
    [04:33.00]Inside
    [04:40.00]
    No time
    [04:45.00]Also inside
    [4:75.00]Time the app cannot read
    [05:00.00]At the clip end
    [05:10.00]After
    """)

    @Test func rowsThatPlayInTheClipAreInTheClip() {
        #expect(inClip(song) == ["Continues into the clip", "Inside", "Also inside"])
        #expect(song.firstClipRow(start: 270, end: 300) == song.rows[2].id)
    }

    @Test func aLineThatStartsBeforeTheClipAndStillShowsIsInTheClip() {
        // "Before the clip" ends at 4:26, where the next line starts: it does not show at 4:30.
        #expect(!inClip(song).contains("Before the clip"))
        #expect(inClip(song, start: 265).first == "Before the clip")
    }

    @Test func emptyRowsAndRowsWithoutATimeAreNeverInTheClip() {
        let texts = inClip(song, start: 0, end: 400)
        #expect(!texts.contains("(4:40.00)"), "An empty timed row only ends the line above it")
        #expect(!texts.contains("No time"))
        #expect(!texts.contains("Time the app cannot read"))
        #expect(texts.count == 7)
    }

    @Test func anEmptyRowEndsTheLineAbove() {
        // "Inside" ends at the empty row at 4:40, so a clip from 4:41 does not have it.
        #expect(inClip(song, start: 281, end: 290) == ["Also inside"])
    }

    @Test func theLyricsTimingAndTheOffsetTagMoveTheRows() {
        // 10 s later: "Before the clip" now plays from 4:30 to 4:36.
        #expect(inClip(song, offset: 10) == ["Before the clip", "Continues into the clip", "Inside", "Also inside"])
        // [offset:+10000] moves all lines 10 s earlier, as LRC reads it.
        let tagged = LyricRows(text: "[offset:+10000]\n" + song.text)
        // "Inside" then ends at 4:30, where the clip starts.
        #expect(inClip(tagged) == ["Also inside", "At the clip end"])
    }

    @Test func theLastLineEndsAtTheEndOfTheSong() {
        let rows = LyricRows(text: "[04:25.00]Last line")
        #expect(inClip(rows) == ["Last line"], "The last line shows for 6 s")
        #expect(inClip(rows, songEnd: 268).isEmpty)
    }

    @Test func rowsOutOfTimeOrderAreTimedInTimeOrder() {
        let rows = LyricRows(text: "[04:45.00]Later\n[04:20.00]Earlier\n[04:35.00]Inside")
        // "Earlier" ends at 4:35, the next line in time, not at 4:45.
        #expect(inClip(rows) == ["Later", "Earlier", "Inside"])
        #expect(rows.firstClipRow(start: 270, end: 300) == rows.rows[0].id, "The first in the order of the rows")
    }

    @Test func theSheetOpensWithOneLineAboveTheFirstClipRow() {
        // The row before "Continues into the clip" goes to the top, under the table header.
        #expect(song.scrollTarget(start: 270, end: 300) == song.rows[1].id)
        // The first row has no row before it.
        #expect(song.scrollTarget(start: 230, end: 240) == song.rows[0].id)
        #expect(song.scrollTarget(start: 600, end: 630) == nil)
        #expect(song.scrollTarget(start: 0, end: 0) == nil)
    }

    @Test func noClipOrNoRowInTheClipGivesNothing() {
        #expect(song.clipRows(start: 300, end: 300).isEmpty)
        #expect(song.firstClipRow(start: 0, end: 0) == nil)
        #expect(LyricRows(text: "Plain line\nAnother line").clipRows(start: 0, end: 30).isEmpty)
        #expect(song.firstClipRow(start: 600, end: 630) == nil)
    }
}

/// The rows editor: adding, deleting and sorting lines can be undone.
@Suite("Lyric rows undo") @MainActor
struct LyricRowsUndoTests {
    @Test func rowChangesUndoAndRedo() {
        let manager = UndoManager()
        manager.groupsByEvent = false
        let editor = LyricRowsEditor()
        editor.undoManager = manager
        editor.load(text: "[00:02.00]B\n[00:01.00]A")
        #expect(editor.lyrics.rows.map(\.text) == ["A", "B"], "The rows load in time order")
        // A time typed in the field (no undo action of the rows) puts A after B.
        editor.lyrics.rows[0].time = "0:03.00"
        let start = editor.lyrics

        func step(_ body: () -> Void) {
            manager.beginUndoGrouping()
            body()
            manager.endUndoGrouping()
        }

        step { editor.addRow(after: nil) }
        #expect(manager.undoActionName == "Add Line")
        step { editor.sortByTime() }
        #expect(manager.undoActionName == "Sort by Time")
        step { editor.deleteRows([editor.lyrics.rows[0].id]) }
        #expect(manager.undoActionName == "Delete Line")
        #expect(editor.text == "\n[00:03.00]A", "The empty line moved with B, and B is deleted")

        manager.undo()
        manager.undo()
        manager.undo()
        #expect(editor.lyrics == start)
        manager.redo()
        #expect(editor.lyrics.rows.count == 3)

        editor.load(text: "Other")
        #expect(!manager.canUndo, "New rows cannot undo to the old rows")
    }
}

/// The Lyrics sheet opens in Lines mode for lyrics with times (S10).
@Suite("Lyrics sheet mode") @MainActor
struct LyricsSheetModeTests {
    @Test func lyricsWithTimesOpenAsLines() {
        #expect(LyricsSheet.Mode.preferred(for: "[00:01.00]A\nB") == .lines)
        #expect(LyricsSheet.Mode.preferred(for: "A\nB") == .text)
        #expect(LyricsSheet.Mode.preferred(for: "") == .text)
    }

    @Test func emptyLinesAtTheEndAreNotAChange() {
        let saved = SongLyrics(songId: 1, editedText: "[00:01.00]A")
        #expect(LyricsSheet.lookUpWarning(text: "\n[00:01.00]A\n", saved: saved) == .editedLyrics)
    }
}
