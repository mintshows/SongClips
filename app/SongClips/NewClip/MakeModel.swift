import Foundation

/// State of the Make screen (the Style screen): the look of the clip. Make adds a render job
/// to the queue of the app (issue #69), so the screen does not wait for the video.
@Observable @MainActor
final class MakeModel: UndoRegistering {
    /// The part of the song. The editor window (issue #70) changes it while you edit the clip.
    var draft: ClipDraft
    private let database: AppDatabase

    /// The look of the video. A new clip starts with the style of the last clip.
    var style: ClipStyle {
        didSet {
            guard !isRestoringStyle else { return }
            undoManager?.registerChange(style.changeName(from: oldValue), on: self, from: oldValue, to: style) { model, value in
                model.isRestoringStyle = true
                model.style = value
                model.isRestoringStyle = false
            }
        }
    }
    @ObservationIgnored private var isRestoringStyle = false
    /// The undo manager of the window. The templates use it too.
    @ObservationIgnored weak var undoManager: UndoManager? {
        didSet { templates.undoManager = undoManager }
    }
    /// False when the clip is made again from the library: then the style of the next new
    /// clip does not change.
    let remembersStyle: Bool
    let templates: TemplateLibrary
    private(set) var song: Song?
    /// The synced lyric lines in the clip, with times from the start of the clip. Empty when the
    /// song has no synced lyrics in this part. The editor window sets them from the lyrics that
    /// it shows.
    var lyricLines: [TimedLyric] = []

    /// `style` is the style of a clip that is made again. Nil for a new clip.
    init(draft: ClipDraft, database: AppDatabase, style: ClipStyle? = nil) {
        self.draft = draft
        self.database = database
        self.style = style ?? TemplateLibrary.newClipStyle(database: database)
        remembersStyle = style == nil
        templates = TemplateLibrary(database: database)
        song = try? database.song(id: draft.songId)
        lyricLines = Self.lyricLines(for: draft, database: database)
    }

    /// The lyric lines of the song in the clip, moved by the lyrics timing of the source (issue #25).
    static func lyricLines(for draft: ClipDraft, database: AppDatabase) -> [TimedLyric] {
        guard let lyrics = try? database.lyrics(songId: draft.songId), lyrics.isSynced else { return [] }
        let offset = (try? database.source(id: draft.sourceId))?.lyricsOffset ?? 0
        return lyrics.lines.timed(offset: offset).inClip(start: draft.startSeconds, length: draft.lengthSeconds)
    }

    func removeUndoActions() {
        undoManager?.removeAllActions(withTarget: self)
        templates.removeUndoActions()
    }

    /// Adds the clip to the render queue. The Style screen then goes away, so Undo cannot change
    /// the style of the clip that renders.
    @discardableResult
    func make(in queue: RenderQueue) -> RenderJob {
        if remembersStyle { ClipStyleDefaults.save(style) }
        removeUndoActions()
        #if os(macOS)
        RenderNotifications.requestPermission()
        #endif
        return queue.start(draft: draft, style: style, lyrics: lyricLines,
                           artworkURL: song?.artworkURL.flatMap(URL.init(string:)))
    }
}
