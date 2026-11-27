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

/// The rows editor: adding, deleting and sorting lines can be undone.
@Suite("Lyric rows undo") @MainActor
struct LyricRowsUndoTests {
    @Test func rowChangesUndoAndRedo() {
        let manager = UndoManager()
        manager.groupsByEvent = false
        let editor = LyricRowsEditor()
        editor.undoManager = manager
        editor.load(text: "[00:02.00]B\n[00:01.00]A")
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
        #expect(editor.text == "\n[00:02.00]B", "The empty line moved with A, and A is deleted")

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
