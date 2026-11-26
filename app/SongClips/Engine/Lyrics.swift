import Foundation

/// One line of time-synced lyrics. `time` is in seconds from the start of the song.
struct LyricLine: Equatable, Hashable, Sendable {
    var time: Double
    var text: String
}

/// Lyrics in the LRC format, as LRCLIB sends them: one line for each lyric line, with its time
/// first, for example "[01:42.50]Line text" (issue #24).
enum LRC {
    /// The timed lines of an LRC text, in time order.
    ///
    /// - A line with more than one time ("[00:12.00][01:30.00]Chorus") gives one line for each time.
    /// - Tags such as "[ar:Artist]" and lines without a time are not lyric lines.
    /// - "[offset:+500]" moves all lines 0.5 s earlier, as the LRC format says.
    /// - Word times of enhanced LRC ("<00:12.34>") are removed from the text.
    /// - A time with no text is kept as an empty line. It shows where a lyric line stops.
    static func parse(_ text: String) -> [LyricLine] {
        var lines: [LyricLine] = []
        var offset = 0.0
        for raw in text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
            var rest = Substring(raw.trimmingCharacters(in: .whitespaces))
            if let match = rest.wholeMatch(of: #/\[offset:\s*([+-]?\d+)\s*\]/#.ignoresCase()), let ms = Double(match.1) {
                offset = ms / 1000
                continue
            }
            var times: [Double] = []
            while let match = rest.prefixMatch(of: #/\[(\d{1,3}):(\d{1,2})(?:[.:](\d{1,3}))?\]/#) {
                guard let minutes = Double(match.1), let seconds = Double(match.2), seconds < 60 else { break }
                let fraction = match.3.flatMap { Double("0.\($0)") } ?? 0
                times.append(minutes * 60 + seconds + fraction)
                rest = rest[match.range.upperBound...]
            }
            guard !times.isEmpty else { continue }
            let words = rest.replacing(#/<\d{1,3}:\d{1,2}(?:[.:]\d{1,3})?>/#, with: "")
                .replacing(#/\s+/#, with: " ")
                .trimmingCharacters(in: .whitespaces)
            lines += times.map { LyricLine(time: $0, text: words) }
        }
        // A stable sort keeps the order of lines with the same time.
        return lines.enumerated()
            .sorted { ($0.element.time, $0.offset) < ($1.element.time, $1.offset) }
            .map { LyricLine(time: max(0, $0.element.time - offset), text: $0.element.text) }
    }

    /// The lines as LRC text.
    static func format(_ lines: [LyricLine]) -> String {
        lines.map { "[\(timestamp($0.time))]\($0.text)" }.joined(separator: "\n")
    }

    /// 102.5 -> "01:42.50"
    static func timestamp(_ seconds: Double) -> String {
        let hundredths = Int((max(0, seconds) * 100).rounded())
        return String(format: "%02d:%02d.%02d", hundredths / 6000, (hundredths / 100) % 60, hundredths % 100)
    }

    /// True when the text has at least one timed line.
    static func isSynced(_ text: String) -> Bool { !parse(text).isEmpty }
}

/// The plain text of the lyrics, without times.
extension Array where Element == LyricLine {
    var plainText: String { map(\.text).joined(separator: "\n") }
}

/// A lyric line with text, as the song plays it: from `start` to `end`, in seconds (issue #25).
struct TimedLyric: Identifiable, Equatable, Sendable {
    /// The place of the line in the lyrics.
    var id: Int
    var start: Double
    var end: Double
    var text: String

    /// True when a part of the line plays between `from` and `to`.
    func overlaps(_ from: Double, _ to: Double) -> Bool { start < to && end > from }

    /// The longest time that a line shows when no line comes after it.
    static let lastLineSeconds = 6.0
}

extension Array where Element == LyricLine {
    /// The lines with text, moved by `offset` seconds. A line ends where the next line starts,
    /// also an empty line. The last line ends `TimedLyric.lastLineSeconds` later, or at `songEnd`.
    func timed(offset: Double = 0, songEnd: Double? = nil) -> [TimedLyric] {
        var result: [TimedLyric] = []
        for (index, line) in enumerated() where !line.text.isEmpty {
            let start = Swift.max(0, line.time + offset)
            var end = index + 1 < count ? self[index + 1].time + offset : start + TimedLyric.lastLineSeconds
            if let songEnd, songEnd > start { end = Swift.min(end, songEnd) }
            result.append(TimedLyric(id: index, start: start, end: Swift.max(end, start), text: line.text))
        }
        return result
    }
}
