import Foundation

/// The rules of the lyrics editor, for the Mac sheet and the iPhone screen (issue #24).
enum LyricsEditing {
    /// The clip in the song, in seconds, with the lyrics timing of its source.
    struct ClipRange: Equatable {
        var start: Double
        var end: Double
        /// The seconds to add to the lyric times for the source, as in the Lyrics tab.
        var offset: Double = 0
        var songEnd: Double?
    }

    /// How the sheet edits the lyrics. Both modes edit the same lyrics.
    enum Mode: Hashable {
        /// A row for each line, with a Time field and a Lyric field.
        case lines
        /// The LRC text, for example to paste whole lyrics.
        case text

        /// Lines for lyrics with times, Text for lyrics without times.
        static func preferred(for text: String) -> Mode { LRC.isSynced(text) ? .lines : .text }

        /// The help lines above the editor: the time format, and in Lines mode how to edit a row.
        var helpLines: [String] {
            switch self {
            case .lines:
                ["Double-click a time or a line to edit it. Times look like 1:42.50."]
            case .text:
                ["A line can start with its time, for example [01:42.50]. Lines with times give synced lyrics."]
            }
        }
    }

    /// Save removes the empty lines at the start and end, so they are not a change.
    static func isSame(_ text: String, _ saved: String) -> Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines) == saved.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// True when `text` has no changes from the saved text: the same text, or the rows that the Lines
    /// editor makes of it. The Lines editor puts the rows in time order when it loads them (issue #144),
    /// and that alone is not a change, so Save stays off until the user changes something.
    static func isUnchanged(_ text: String, saved: String) -> Bool {
        isSame(text, saved) || isSame(text, LyricRows.timeOrdered(text: saved).text)
    }

    /// Why Look Up Lyrics Again asks first: the lookup replaces text that the user wrote.
    enum LookUpWarning: Equatable {
        /// The text has changes that are not saved. They are lost.
        case unsavedChanges
        /// The saved lyrics are the edits of the user. Undo can put them back.
        case editedLyrics

        var message: String {
            switch self {
            case .unsavedChanges: "The lookup replaces the text. Your changes that are not saved are lost."
            case .editedLyrics: "The lookup replaces the lyrics that you edited. Edit > Undo puts them back."
            }
        }
    }

    /// The warning for Look Up Lyrics Again. Nil when the text has no edits, so the lookup runs at once.
    static func lookUpWarning(text: String, saved: SongLyrics?) -> LookUpWarning? {
        if !isUnchanged(text, saved: saved?.editableText ?? "") { return .unsavedChanges }
        if saved?.isEdited == true { return .editedLyrics }
        return nil
    }
}
