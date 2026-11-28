import Foundation
import Observation

/// One row of the Lines editor in the Lyrics sheet: the time of a line and its text.
struct LyricRow: Identifiable, Equatable, Sendable {
    /// The text line that a row came from, with the time and text that the row showed for it.
    struct Source: Equatable, Sendable {
        var line: String
        var time: String
        var text: String
    }

    var id = UUID()
    /// The time as the field shows it, for example "1:42.50". Empty when the line has no time.
    var time = ""
    var text = ""
    /// While the row has no changes, it is written back as this line, so the text stays as it was.
    var source: Source?

    /// The time in seconds. Nil when the line has no time, or the app cannot read the time.
    var seconds: Double? { LyricRows.seconds(time) }
    /// True when the row has a time that the app cannot read.
    var hasUnreadableTime: Bool { !time.trimmingCharacters(in: .whitespaces).isEmpty && seconds == nil }
}

/// The lyrics as rows for the Lines editor, and back to LRC text. Tags such as "[ar:Artist]" and
/// "[offset:+500]" are not rows. They are kept as they are and written first.
struct LyricRows: Equatable, Sendable {
    var tags: [String] = []
    var rows: [LyricRow] = []

    /// The tags of the LRC format. Other lines in brackets, for example "[Chorus]", are lyric lines.
    private static let tagNames: Set<String> = ["ti", "ar", "al", "au", "lr", "length", "by", "offset", "re", "tool", "ve", "#"]

    init(tags: [String] = [], rows: [LyricRow] = []) {
        self.tags = tags
        self.rows = rows
    }

    /// The rows of an LRC text, in the order of the text.
    ///
    /// - A line with more than one time ("[00:12.00][01:30.00]Chorus") gives one row for each time.
    /// - A line without a time is a row without a time. An empty line is an empty row.
    /// - A time that the app cannot read, for example "[01:75.00]", stays in the Time field, marked.
    /// - Empty lines at the start and end are removed. Save removes them too.
    init(text: String) {
        var lines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map(String.init)
        while lines.first?.trimmingCharacters(in: .whitespaces).isEmpty == true { lines.removeFirst() }
        while lines.last?.trimmingCharacters(in: .whitespaces).isEmpty == true { lines.removeLast() }
        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if Self.isTag(trimmed) {
                tags.append(line)
                continue
            }
            let (times, rest) = Self.splitTimes(trimmed)
            let text = rest.trimmingCharacters(in: .whitespaces)
            switch times.count {
            case 0:
                rows.append(LyricRow(text: text, source: .init(line: line, time: "", text: text)))
            case 1:
                rows.append(LyricRow(time: times[0], text: text, source: .init(line: line, time: times[0], text: text)))
            default:
                rows += times.map { LyricRow(time: $0, text: text) }
            }
        }
    }

    /// The rows of an LRC text in time order, as the Lines editor loads them (issue #144). LRCLIB data
    /// can have an empty end line before the time of the last line. A row without a time stays after
    /// the timed row above it (`sortByTime`). Rows without changes keep their text lines.
    static func timeOrdered(text: String) -> LyricRows {
        var rows = LyricRows(text: text)
        rows.sortByTime()
        return rows
    }

    /// The rows as LRC text: the tags first, then one line for each row.
    var text: String {
        (tags + rows.map(Self.line)).joined(separator: "\n")
    }

    /// The place of the first row with a time that the app cannot read, from 1. Nil when all times are good.
    var firstUnreadableRow: Int? {
        rows.firstIndex(where: \.hasUnreadableTime).map { $0 + 1 }
    }

    /// True when the times of the rows go up. Rows without a time do not count. Empty rows do
    /// not count either: an empty timed line only ends the line above it, and LRCLIB data often
    /// has one a little out of order at the end.
    var isInTimeOrder: Bool {
        let times = rows.filter { !$0.text.trimmingCharacters(in: .whitespaces).isEmpty }.compactMap(\.seconds)
        return zip(times, times.dropFirst()).allSatisfy { $0 <= $1 }
    }

    /// The rows that play in the clip from `start` to `end`, in seconds from the start of the song:
    /// a row that still shows at the clip start, or that starts inside the clip. The rows are timed
    /// as the Lyrics tab times them (`timed(offset:songEnd:)`): in time order, a line ends where the
    /// next timed row starts, also an empty one, and `offset` is the lyrics timing of the source.
    /// Rows without text and rows without a time that the app can read are never in the clip.
    func clipRows(start: Double, end: Double, offset: Double = 0, songEnd: Double? = nil) -> Set<LyricRow.ID> {
        guard end > start else { return [] }
        // "[offset:+500]" moves all lines 0.5 s earlier, as `LRC.parse` reads it.
        let tagOffset = tags.lazy.compactMap { tag in
            tag.trimmingCharacters(in: .whitespaces)
                .wholeMatch(of: #/\[offset:\s*([+-]?\d+)\s*\]/#.ignoresCase()).flatMap { Double($0.1) }
        }.last.map { $0 / 1000 } ?? 0
        // A stable sort keeps the order of rows with the same time.
        let timed = rows.compactMap { row in row.seconds.map { (row: row, seconds: $0) } }
            .enumerated()
            .sorted { ($0.element.seconds, $0.offset) < ($1.element.seconds, $1.offset) }
            .map(\.element)
        let lines = timed.map {
            LyricLine(time: max(0, $0.seconds - tagOffset), text: $0.row.text.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        return Set(lines.timed(offset: offset, songEnd: songEnd)
            .filter { $0.overlaps(start, end) }
            .map { timed[$0.id].row.id })
    }

    /// The first row in the order of the rows that plays in the clip. Nil when no row does.
    func firstClipRow(start: Double, end: Double, offset: Double = 0, songEnd: Double? = nil) -> LyricRow.ID? {
        let ids = clipRows(start: start, end: end, offset: offset, songEnd: songEnd)
        return rows.first { ids.contains($0.id) }?.id
    }

    /// The row that the Lines editor scrolls to the top when it opens (issue #144): the row before
    /// the first clip row. The table header covers part of the top row, so the first clip row shows
    /// in full under it, with one earlier line as context. The first clip row itself when it is the
    /// first row. Nil when no row plays in the clip.
    func scrollTarget(start: Double, end: Double, offset: Double = 0, songEnd: Double? = nil) -> LyricRow.ID? {
        guard let first = firstClipRow(start: start, end: end, offset: offset, songEnd: songEnd),
              let index = rows.firstIndex(where: { $0.id == first }) else { return nil }
        return rows[max(0, index - 1)].id
    }

    // MARK: Editing

    /// Adds an empty row after the row `id`, or at the end. Returns the new row.
    @discardableResult
    mutating func addRow(after id: LyricRow.ID?) -> LyricRow.ID {
        let row = LyricRow()
        let index = id.flatMap { id in rows.firstIndex { $0.id == id } }.map { $0 + 1 } ?? rows.endIndex
        rows.insert(row, at: index)
        return row.id
    }

    /// Removes the rows. Returns the row that comes after them, for the selection.
    @discardableResult
    mutating func deleteRows(_ ids: Set<LyricRow.ID>) -> LyricRow.ID? {
        guard let last = rows.lastIndex(where: { ids.contains($0.id) }) else { return nil }
        let next = rows[(last + 1)...].first { !ids.contains($0.id) } ?? rows[..<last].last { !ids.contains($0.id) }
        rows.removeAll { ids.contains($0.id) }
        return next?.id
    }

    /// Puts the rows in time order. A row without a time moves with the timed row above it.
    /// Rows without a time at the start stay at the start.
    mutating func sortByTime() {
        var groups: [[LyricRow]] = []
        for row in rows {
            if row.seconds != nil || groups.isEmpty { groups.append([row]) } else { groups[groups.count - 1].append(row) }
        }
        let lead = groups.first.map { $0[0].seconds == nil } == true ? groups.removeFirst() : []
        // A stable sort keeps the order of rows with the same time.
        let sorted = groups.enumerated()
            .sorted { ($0.element[0].seconds ?? 0, $0.offset) < ($1.element[0].seconds ?? 0, $1.offset) }
            .flatMap(\.element)
        rows = lead + sorted
    }

    // MARK: Times

    /// "1:42.50", "01:42.5", "[01:42.50]" or "1:02:03" (as LRC reads it) -> seconds. Nil for other text.
    static func seconds(_ time: String) -> Double? {
        var time = Substring(time.trimmingCharacters(in: .whitespaces))
        if time.hasPrefix("["), time.hasSuffix("]") { time = time.dropFirst().dropLast() }
        guard let match = time.wholeMatch(of: #/(\d{1,3}):(\d{1,2})(?:[.:](\d{1,3}))?/#),
              let minutes = Double(match.1), let seconds = Double(match.2), seconds < 60 else { return nil }
        let fraction = match.3.flatMap { Double("0.\($0)") } ?? 0
        return minutes * 60 + seconds + fraction
    }

    /// 102.5 -> "1:42.50", as the Time field shows it.
    static func fieldTime(_ seconds: Double) -> String {
        let hundredths = Int((max(0, seconds) * 100).rounded())
        return String(format: "%d:%02d.%02d", hundredths / 6000, (hundredths / 100) % 60, hundredths % 100)
    }

    /// The line numbers of an LRC text, from 1, that start with a time the app cannot read.
    static func unreadableTimeLines(in text: String) -> [Int] {
        text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).enumerated().compactMap { index, line in
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !isTag(trimmed) else { return nil }
            return splitTimes(trimmed).times.contains { seconds($0) == nil } ? index + 1 : nil
        }
    }

    // MARK: Lines

    private static func isTag(_ line: String) -> Bool {
        guard let match = line.wholeMatch(of: #/\[([^\[\]:]+):[^\[\]]*\]/#) else { return false }
        return tagNames.contains(match.1.trimmingCharacters(in: .whitespaces).lowercased())
    }

    /// The times at the start of a line, as the field shows them, and the rest of the line.
    /// A bracket with digits, ":" and "." only is a time, also when the app cannot read it.
    private static func splitTimes(_ line: String) -> (times: [String], rest: Substring) {
        var rest = Substring(line)
        var times: [String] = []
        while let match = rest.prefixMatch(of: #/\[([\d:.]*:[\d:.]*)\]/#), match.1.contains(where: \.isNumber) {
            let raw = String(match.1)
            times.append(seconds(raw).map(fieldTime) ?? raw)
            rest = rest[match.range.upperBound...]
        }
        return (times, rest)
    }

    private static func line(_ row: LyricRow) -> String {
        if let source = row.source, source.time == row.time, source.text == row.text { return source.line }
        // A lyric line is one line of text.
        let text = row.text.split(whereSeparator: \.isNewline).joined(separator: " ")
        let time = row.time.trimmingCharacters(in: .whitespaces)
        if time.isEmpty { return text }
        if let seconds = seconds(time) { return "[\(LRC.timestamp(seconds))]\(text)" }
        // The time stays in the text as it was typed, so Text mode shows it and the Lines editor marks it again.
        let bare = time.hasPrefix("[") && time.hasSuffix("]") ? String(time.dropFirst().dropLast()) : time
        return "[\(bare)]\(text)"
    }
}

/// The rows of the Lines editor. Adding, deleting and sorting rows can be undone. Changes inside
/// a field use the undo of the field.
@Observable @MainActor
final class LyricRowsEditor: UndoRegistering {
    var lyrics = LyricRows()
    @ObservationIgnored weak var undoManager: UndoManager?

    /// Starts again with the rows of `text`, in time order. Earlier row changes can no longer be undone.
    func load(text: String) {
        removeUndoActions()
        lyrics = LyricRows.timeOrdered(text: text)
    }

    var text: String { lyrics.text }

    @discardableResult
    func addRow(after id: LyricRow.ID?) -> LyricRow.ID {
        var new = lyrics
        let row = new.addRow(after: id)
        change("Add Line", to: new)
        return row
    }

    @discardableResult
    func deleteRows(_ ids: Set<LyricRow.ID>) -> LyricRow.ID? {
        var new = lyrics
        let next = new.deleteRows(ids)
        change(ids.count == 1 ? "Delete Line" : "Delete Lines", to: new)
        return next
    }

    func sortByTime() {
        var new = lyrics
        new.sortByTime()
        change("Sort by Time", to: new)
    }

    private func change(_ name: String, to new: LyricRows) {
        let old = lyrics
        lyrics = new
        undoManager?.registerChange(name, on: self, from: old, to: new) { $0.lyrics = $1 }
    }
}
