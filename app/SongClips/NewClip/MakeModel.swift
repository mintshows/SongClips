import Foundation

/// State of the Make screen: runs the engine, follows its steps and saves the clip in the library.
@Observable @MainActor
final class MakeModel: UndoRegistering {
    enum Phase: Equatable {
        case choosing
        case making
        case done(ClipSummary)
        case failed(String)
    }

    let draft: ClipDraft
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
    private(set) var phase: Phase = .choosing
    private(set) var song: Song?
    /// The synced lyric lines in the clip, with times from the start of the clip. Empty when the
    /// song has no synced lyrics in this part.
    private(set) var lyricLines: [TimedLyric] = []
    /// The step that runs now. Nil before the first step.
    private(set) var step: MakeStep?
    /// The last message from the engine, for example "  using iTunes (In Rainbows)".
    private(set) var lastMessage = ""
    /// What happened with Photos for the finished clip. Nil while it runs or when the setting is off.
    private(set) var photosMessage: String?
    private(set) var isSavingToPhotos = false
    private var job: Task<Void, Never>?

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

    var isMaking: Bool { phase == .making }

    func removeUndoActions() {
        undoManager?.removeAllActions(withTarget: self)
        templates.removeUndoActions()
    }

    func make() {
        guard !isMaking else { return }
        phase = .making
        // The Style screen goes away, so Undo cannot change the style of the clip that is made.
        removeUndoActions()
        if remembersStyle { ClipStyleDefaults.save(style) }
        step = nil
        lastMessage = ""
        job = Task { await run() }
    }

    func cancel() {
        job?.cancel()
        job = nil
    }

    private func run() async {
        let uuid = UUID().uuidString
        let folder = AppInfo.clipsFolder.appending(path: uuid, directoryHint: .isDirectory)
        do {
            guard let song = try database.song(id: draft.songId),
                  let source = try database.source(id: draft.sourceId) else {
                throw EngineError(message: "The song is no longer in the library.")
            }
            let audio = source.audioPath
                .map(AppInfo.fileURL(forLibraryPath:))
                .flatMap { FileManager.default.fileExists(atPath: $0.path) ? $0 : nil }
            let request = MakeClipRequest(
                song: song, source: source,
                startSeconds: draft.startSeconds, lengthSeconds: draft.lengthSeconds,
                fadeIn: draft.fadeIn, fadeOut: draft.fadeOut, style: style, lyrics: lyricLines,
                audioFile: audio, outputFolder: folder)

            let result = try await EngineAPI.makeClip(request) { step, message in
                Task { @MainActor [weak self] in self?.show(step: step, message: message) }
            }
            try Task.checkCancellation()

            let records = MadeClip.records(for: request, clipUUID: uuid, result: result)
            let saved = try database.insertClip(records.clip, renders: records.renders)
            step = .done
            let summary = ClipSummary(clip: saved.clip, song: song, source: source, renders: saved.renders, posts: [])
            phase = .done(summary)
            if PhotosSettings.isEnabled { await saveToPhotos(summary) }
        } catch {
            try? FileManager.default.removeItem(at: folder)
            if Task.isCancelled || error is CancellationError {
                phase = .choosing
            } else {
                phase = .failed(error.localizedDescription)
            }
        }
        job = nil
    }

    func saveToPhotos(_ summary: ClipSummary) async {
        guard let video = summary.render(.video) else { return }
        isSavingToPhotos = true
        photosMessage = nil
        do {
            photosMessage = try await PhotosSaver.save(video: AppInfo.fileURL(forLibraryPath: video.path)).message
        } catch {
            photosMessage = "Not added to Photos: \(error.localizedDescription)"
        }
        isSavingToPhotos = false
    }

    private func show(step newStep: MakeStep?, message: String) {
        guard isMaking else { return }
        if let newStep { step = newStep }
        let text = message.trimmingCharacters(in: .whitespaces)
        if !text.isEmpty { lastMessage = text }
    }

    func tryAgain() {
        phase = .choosing
        make()
    }
}
