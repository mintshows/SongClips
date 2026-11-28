import SwiftUI

/// What opens an editor window (issue #70). Each value is new, so each New Clip opens its own window.
struct EditorRequest: Codable, Hashable {
    var id = UUID()
    /// A search to run when the window opens: a song name, or a YouTube or Apple Music link.
    var search: String?
}

/// The models of the clip in an editor window: the audio and the clip window, the lyrics, and the look.
@Observable @MainActor
final class EditorSession {
    let clip: ClipModel
    let lyrics: LyricsModel
    let look: MakeModel
    private let database: AppDatabase
    /// The artwork for the preview, from iTunes. The video uses the cover that the engine finds.
    var previewArt: NSImage?
    /// The image file of the user in the style, read one time for each file.
    var ownImage: (path: String, image: NSImage?)?

    /// `style` is for tests. Nil: the clip starts with the look for new clips.
    init(target: ClipTarget, database: AppDatabase, lyricsClient: LRCLibClient = .app(), style: ClipStyle? = nil) {
        clip = ClipModel(target: target, database: database)
        lyrics = LyricsModel(songId: target.songId, database: database, client: lyricsClient)
        look = MakeModel(draft: clip.draft, database: database, style: style)
        self.database = database
    }

    /// Reads the lyrics from the library, or looks them up on LRCLIB. The song comes from the
    /// library, so the lookup does not wait for the audio.
    func loadLyrics() async {
        guard let song = try? database.song(id: clip.target.songId) else { return }
        let seconds = (try? database.source(id: clip.target.sourceId))?.durationSeconds
        await lyrics.load(song: song, seconds: seconds)
    }

    var isReady: Bool { clip.phase == .ready }

    /// The synced lyric lines of the song, moved by the lyrics timing. Times are from the start of the song.
    var songLines: [TimedLyric] {
        guard lyrics.lyrics?.isSynced == true else { return [] }
        return lyrics.lines.timed(offset: clip.lyricsOffset, songEnd: clip.duration)
    }

    /// The synced lyric lines in the clip, with times from the start of the clip.
    var clipLines: [TimedLyric] {
        songLines.inClip(start: clip.start, length: clip.end - clip.start)
    }

    /// The text and images of the preview and of the template pictures.
    var content: ClipContent {
        let style = look.style
        return ClipContent(art: previewArt, artist: clip.target.artist, title: clip.target.title,
                           ownImage: ownImage?.path == style.ownImage?.path ? ownImage?.image : nil,
                           lyrics: clipLines)
    }

    /// Adds the clip to the render queue, with the part of the song and the lyrics of the editor.
    @discardableResult
    func make(in queue: RenderQueue) -> RenderJob {
        clip.stop()
        look.draft = clip.draft
        look.lyricLines = clipLines
        return look.make(in: queue)
    }
}

/// The tabs of the inspector in the editor window.
enum EditorTab: String, CaseIterable, Identifiable {
    case look, lyrics

    var id: Self { self }

    var title: String {
        switch self {
        case .look: "Look"
        case .lyrics: "Lyrics"
        }
    }
}

/// One new clip in its own window (issue #70). The search field in the toolbar finds the song.
/// The window then shows the preview, the timeline with the waveform and the lyrics, and an
/// inspector for the look. Make Clip puts the clip in the render queue and closes the window.
struct EditorView: View {
    let request: EditorRequest
    var database: AppDatabase

    @State private var find = FindModel()
    @State private var session: EditorSession?
    /// True while the search results show. They cover the clip when the window has one.
    @State private var showsResults = true
    @State private var showsInspector = true
    @State private var tab: EditorTab = .look
    @State private var searchFocused = false
    @Environment(\.renderQueue) private var queue
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            if let session {
                EditorClipView(session: session, isCovered: showsResults, tab: $tab)
                    .id(ObjectIdentifier(session))
            }
            if showsResults || session == nil {
                FindView(model: find, onNext: choose, onCancel: session == nil ? nil : { showsResults = false },
                         inspectorShowsUseButton: showsInspector)
                    .background(.background)
            }
        }
        .frame(minWidth: 900, minHeight: 600)
        .navigationTitle(session?.clip.target.title ?? "New Clip")
        .navigationSubtitle(EditorView.subtitle(artist: session?.clip.target.artist))
        .searchable(text: $find.query, isPresented: $searchFocused, placement: .toolbar,
                    prompt: "Song, artist or YouTube link")
        .onSubmit(of: .search) {
            session?.clip.stop()
            find.submit()
            showsResults = true
        }
        .toolbar { toolbar }
        .inspector(isPresented: $showsInspector) {
            Group {
                if let session, !showsResults {
                    EditorInspector(session: session, look: session.look, tab: $tab)
                } else {
                    findStep
                }
            }
            .inspectorColumnWidth(min: 300, ideal: 340, max: 460)
        }
        .focusedSceneValue(\.clipScreen, session.flatMap { session in
            showsResults ? nil : ClipScreenActions(model: session.clip,
                                                   editLyrics: { tab = .lyrics; EditorClipView.editLyrics(session) },
                                                   next: make)
        })
        .focusedSceneValue(\.styleScreen, queue == nil || session == nil || showsResults ? nil : StyleScreenActions(make: make))
        .opensNewClipRequests()
        .task {
            #if DEBUG
            // Test hook: -SCEditorTab look|lyrics opens this tab of the inspector.
            if let value = UserDefaults.standard.string(forKey: "SCEditorTab"), let choice = EditorTab(rawValue: value) {
                tab = choice
            }
            #endif
            if let text = request.search {
                find.query = text
                find.submit()
            } else {
                searchFocused = true
            }
            #if DEBUG
            // Test hook: -SCAutoNext YES uses the best source when the search is done.
            guard request.search != nil, UserDefaults.standard.bool(forKey: "SCAutoNext") else { return }
            while !Task.isCancelled {
                if find.hasSearched, let song = find.selectedSong, let source = find.selectedSource, !find.isLoadingSources {
                    choose(song: song, source: source)
                    return
                }
                try? await Task.sleep(for: .milliseconds(250))
            }
            #endif
        }
        #if DEBUG
        // Test hook: -SCAutoMake YES makes the clip when the audio is ready.
        .onChange(of: session?.isReady == true) { _, ready in
            if ready, UserDefaults.standard.bool(forKey: "SCAutoMake") { make() }
        }
        #endif
    }

    /// The inspector while the search results show: it follows the selection (S05).
    @ViewBuilder
    private var findStep: some View {
        switch FindView.inspectorStep(hasSong: find.selectedSong != nil, hasSource: find.selectedSource != nil) {
        case .useSource:
            if let song = find.selectedSong, let source = find.selectedSource {
                SourceSummaryView(model: find, song: song, source: source, hasClip: session != nil, onNext: choose)
            }
        case .chooseSource:
            // A song is selected in the results: the next step is its audio source.
            ContentUnavailableView("Choose an Audio Source", systemImage: "play.rectangle",
                                   description: Text("Select a YouTube source, then choose Use This Audio. The editor opens with that audio, and you choose the look here."))
        case .noSong:
            ContentUnavailableView("No Song Yet", systemImage: "music.note",
                                   description: Text("Find a song with the search field in the toolbar. Then choose its look here."))
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        if let queue, !queue.jobs.isEmpty {
            ToolbarItem(placement: .primaryAction) {
                RenderJobsButton(queue: queue) { id in
                    showMainWindow()
                    AppServices.shared.showClip(id)
                }
            }
        }
        ToolbarItem(placement: .primaryAction) {
            Button(action: make) {
                Label("Make Clip", systemImage: "film")
                    .labelStyle(.titleAndIcon)
            }
            .buttonStyle(.borderedProminent)
            .disabled(makeBlocker != nil)
            .help(makeBlocker ?? "Make the video. It renders in the background, and you can start the next clip at once (⌘↩)")
        }
        ToolbarItem(placement: .primaryAction) {
            Button {
                showsInspector.toggle()
            } label: {
                Label(showsInspector ? "Hide Inspector" : "Show Inspector", systemImage: "sidebar.trailing")
            }
            .help(showsInspector ? "Hide the inspector" : "Show the inspector")
        }
    }

    /// The length of the source next to the timeline: the length of the audio when it is loaded,
    /// so it is the same as the end of the ruler (D4). Before that, the length that YouTube gives.
    nonisolated static func sourceLength(audio: Double, listed: Double?) -> Double? {
        audio > 0 ? audio : listed
    }

    /// The artist of the clip in the window. Before a song is chosen, the step of the search.
    nonisolated static func subtitle(artist: String?) -> String {
        artist ?? "Choose a song and an audio source"
    }

    /// Why Make Clip is not available now, for its help tag. Nil when it is available.
    private var makeBlocker: String? {
        EditorView.makeBlocker(hasQueue: queue != nil, hasSession: session != nil,
                               isReady: session?.isReady == true, showsResults: showsResults)
    }

    static func makeBlocker(hasQueue: Bool, hasSession: Bool, isReady: Bool, showsResults: Bool) -> String? {
        if !hasQueue { return "The app cannot make clips now." }
        if !hasSession { return "Find a song and choose its audio first." }
        if showsResults { return "Choose Use This Audio, or go back to the clip, first." }
        if !isReady { return "The song audio is not ready yet." }
        return nil
    }

    /// Saves the song and source in the library, then shows the clip of that song.
    private func choose(song: SearchSong, source: SourceResult) {
        do {
            let savedSong = try database.saveSong(Song(
                artist: song.artist, title: song.song, album: song.album, year: song.year,
                durationSeconds: song.seconds, artworkURL: song.artwork, itunesTrackId: song.trackId))
            let savedSource = try database.saveSource(Source(
                songId: savedSong.id!, youtubeId: source.youtubeId ?? source.url, url: source.url,
                title: source.displayTitle, channel: source.channel, durationSeconds: source.duration,
                isLive: source.isLive))
            session?.clip.stop()
            // A new song starts with the look of the clip before it in this window.
            let style = session?.look.style
            let next = EditorSession(target: ClipTarget(songId: savedSong.id!, sourceId: savedSource.id!,
                                                        title: song.song, artist: song.artist), database: database)
            if let style { next.look.style = style }
            session = next
            showsResults = false
        } catch {
            find.errorMessage = "The library could not save the song: \(error.localizedDescription)"
        }
    }

    /// Puts the clip in the render queue. The window closes, and the main window shows the progress.
    private func make() {
        guard let queue, let session, session.isReady else { return }
        session.make(in: queue)
        showMainWindow()
        dismiss()
    }

    /// Brings the main window to the front, or opens one when no main window is open.
    private func showMainWindow() {
        let main = NSApp.windows.first { window in
            window.isVisible && window.identifier?.rawValue.hasPrefix(AppInfo.mainWindowID) == true
        }
        if let main {
            main.makeKeyAndOrderFront(nil)
        } else {
            openWindow(id: AppInfo.mainWindowID)
        }
    }
}

// MARK: - Clip

/// The clip in the editor window: the preview in the middle and the timeline at the bottom.
private struct EditorClipView: View {
    var session: EditorSession
    /// True while the search results cover this view. Then the keyboard does not play the clip.
    var isCovered: Bool
    @Binding var tab: EditorTab

    @State private var showsLyrics = false

    private var clip: ClipModel { session.clip }

    /// The menu item Edit Lyrics asks the clip view of the window to open the sheet.
    @MainActor static func editLyrics(_ session: EditorSession) {
        NotificationCenter.default.post(name: .editLyrics, object: session)
    }

    var body: some View {
        // A ZStack, not a Group: the modifiers of a Group go to each child, so a new phase would
        // cancel the tasks and start them again.
        ZStack {
            switch clip.phase {
            case .loading, .downloading, .stopped:
                // The preview and the Look inspector work while the audio loads (S08).
                VStack(spacing: 0) {
                    preview
                    Divider()
                    audioStatus
                }
            case .failed(let message):
                ContentUnavailableView {
                    Label("The audio is not available", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(message).textSelection(.enabled)
                } actions: {
                    Button("Try Again") { Task { await clip.retry() } }
                }
            case .ready:
                VStack(spacing: 0) {
                    preview
                    Divider()
                    EditorTimeline(session: session, isCovered: isCovered)
                }
            }
        }
        .task { await clip.prepare() }
        // The lyrics load at the same time as the audio.
        .task { await session.loadLyrics() }
        .task(id: clip.song?.artworkURL) {
            guard let url = clip.song?.artworkURL.flatMap(URL.init(string:)),
                  let (data, _) = try? await URLSession.shared.data(from: url) else { return }
            session.previewArt = NSImage(data: data)
        }
        .task(id: session.look.style.ownImage?.path) {
            guard let own = session.look.style.ownImage else { session.ownImage = nil; return }
            session.ownImage = (own.path, own.load())
        }
        .sheet(isPresented: $showsLyrics) {
            if let song = clip.song {
                // The rows in the clip are marked, and the sheet opens at the first of them (D1).
                // The clip is known when the audio is ready.
                LyricsSheet(model: session.lyrics, song: song, seconds: clip.source?.durationSeconds,
                            clip: session.isReady
                                ? .init(start: clip.start, end: clip.end, offset: clip.lyricsOffset, songEnd: clip.duration)
                                : nil)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .editLyrics)) { note in
            if (note.object as? EditorSession) === session, clip.song != nil { showsLyrics = true }
        }
        .onChange(of: isCovered) { _, covered in if covered { clip.stop() } }
        #if DEBUG
        // Test hook: -SCOpenLyrics YES opens the Lyrics sheet when the lyrics are loaded.
        .onChange(of: session.lyrics.phase) { _, phase in
            if UserDefaults.standard.bool(forKey: "SCOpenLyrics"), phase != .searching, phase != .idle, clip.song != nil {
                showsLyrics = true
            }
        }
        #endif
        .onDisappear { clip.stop() }
        .registersUndo(in: [session.clip, session.lyrics, session.look])
        .environment(\.editLyrics, { if clip.song != nil { showsLyrics = true } })
    }

    /// The state of the song audio, where the waveform shows when the audio is ready.
    private var audioStatus: some View {
        VStack(alignment: .leading, spacing: 10) {
            switch clip.phase {
            case .downloading(let progress):
                HStack(alignment: .firstTextBaseline) {
                    Text("Downloading the song audio…").font(.headline)
                    Spacer()
                    if let progress {
                        Text(progress.formatted(.percent.precision(.fractionLength(0))))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    Button("Cancel Download") { clip.cancelDownload() }
                        .help("Stop the download. You can start it again.")
                }
                ProgressView(value: progress)
                    .progressViewStyle(.linear)
                VStack(alignment: .leading, spacing: 4) {
                    // What works now and what waits for the download (S08): the user acts on it,
                    // so it has the label color. The note about the audio is secondary.
                    Text("You can choose the look now. Clip timing and Make Clip work when the download is done.")
                        .foregroundStyle(.primary)
                    Text("This happens once per song. The app keeps the audio for later clips.")
                        .foregroundStyle(.secondary)
                }
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
            case .stopped:
                HStack(alignment: .firstTextBaseline) {
                    Label("The download is stopped.", systemImage: "stop.circle")
                        .font(.headline)
                    Spacer()
                    Button("Download Again") { Task { await clip.retry() } }
                        .buttonStyle(.borderedProminent)
                }
                // The reason for Download Again, so it has the label color.
                Text("The editor needs the song audio for the waveform and the clip.")
                    .font(.callout)
                    .foregroundStyle(.primary)
            case .loading(let message):
                Text(message).font(.headline)
                ProgressView()
                    .progressViewStyle(.linear)
            case .ready, .failed:
                EmptyView()
            }
        }
        .frame(maxWidth: 620, alignment: .leading)
        .padding(.horizontal, 24)
        .padding(.vertical, 28)
        .frame(maxWidth: .infinity, minHeight: 180)
    }

    // MARK: Preview

    private var preview: some View {
        let style = session.look.style
        return GeometryReader { box in
            let height = min(box.size.height, box.size.width / style.format.aspectRatio)
            ClipFramePreview(content: session.content, style: style, height: max(height, 80),
                             // Before the audio is ready, the song has no length yet.
                             seconds: clip.phase == .ready ? clip.end - clip.start : clip.length,
                             clock: clip.isPlaying ? clip.playhead - clip.start : nil)
                .frame(width: box.size.width, height: box.size.height)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.background.secondary)
    }
}

extension Notification.Name {
    /// Opens Edit Lyrics in the editor window of the session (the object).
    static let editLyrics = Notification.Name("SongClips.editLyrics")
}

extension EnvironmentValues {
    /// Opens the Edit Lyrics sheet of the editor window.
    @Entry var editLyrics: () -> Void = {}
}

// MARK: - Timeline

/// The bottom of the editor window (issue #88): Play and the start and length of the clip, the
/// clip window on the waveform, the lyric lane, then the fades and the audio source. All controls
/// of the clip window are next to the waveform that they change.
private struct EditorTimeline: View {
    var session: EditorSession
    var isCovered: Bool

    private var clip: ClipModel { session.clip }
    /// The width of the names at the left of the lanes.
    private let labelWidth: CGFloat = 58

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            transport
            lane("Audio") {
                WaveformView(waveform: clip.waveform, start: clip.start, length: clip.length,
                             playhead: clip.isPlaying ? clip.playhead : nil,
                             onDrag: { clip.drag(to: $0) }, onDragEnd: { clip.endDrag() },
                             onSetStart: { clip.setStart($0) })
                    .frame(height: 84)
                    .help(WaveformView.helpText)
            }
            lane("Lyrics") {
                LyricLaneView(lyrics: session.lyrics, lines: session.songLines, duration: clip.duration,
                              start: clip.start, end: clip.end, offset: clip.lyricsOffset,
                              playhead: clip.isPlaying ? clip.playhead : nil,
                              onDrag: { clip.dragLyrics(to: $0) }, onDragEnd: { clip.endLyricsDrag() },
                              onSelect: { clip.startAtLyric($0.start) },
                              onNudge: { clip.nudgeLyrics(by: $0) })
                    .frame(height: LyricLaneView.height(isEmpty: session.songLines.isEmpty))
            }
            timeAxis
                .padding(.leading, labelWidth + 8)
            if let message = clip.lyricsOffsetError {
                ErrorText(message, symbolColor: .red).font(.callout)
            }
            Divider()
            clipOptions
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private var transport: some View {
        HStack(spacing: 10) {
            Button {
                clip.togglePlay()
            } label: {
                Label(clip.isPlaying ? "Pause" : "Play", systemImage: clip.isPlaying ? "pause.fill" : "play.fill")
                    .frame(minWidth: 70)
            }
            .keyboardShortcut(.space, modifiers: [])
            .disabled(isCovered)
            .help("Play the clip with its sound and the preview (Space bar)")
            Text("\(formatTime(clip.isPlaying ? clip.playhead - clip.start : 0)) / \(formatTime(clip.end - clip.start))")
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .fixedSize()
            Divider().frame(height: 16)
            startControls
            Divider().frame(height: 16)
            lengthPicker
            Spacer(minLength: 8)
            // The title goes away when the pane is narrow.
            ViewThatFits(in: .horizontal) {
                loudestPart.labelStyle(.titleAndIcon)
                loudestPart.labelStyle(.iconOnly)
            }
        }
        .controlSize(.regular)
    }

    /// −1 s, the start time, +1 s.
    private var startControls: some View {
        HStack(spacing: 4) {
            Text("Start").foregroundStyle(.secondary)
            Button {
                clip.nudge(by: -1)
            } label: {
                Image(systemName: "chevron.left")
            }
            .accessibilityLabel("Start 1 second earlier")
            .help("Start 1 second earlier")
            StartField(start: clip.start) { clip.setStart($0) }
            Button {
                clip.nudge(by: 1)
            } label: {
                Image(systemName: "chevron.right")
            }
            .accessibilityLabel("Start 1 second later")
            .help("Start 1 second later")
            // The end of the clip window, so the range is clear without the waveform.
            HStack(spacing: 4) {
                Text("End").foregroundStyle(.secondary)
                Text(formatTenths(clip.end)).monospacedDigit()
            }
            .padding(.leading, 8)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Ends at \(formatTenths(clip.end))")
        }
        .fixedSize()
    }

    private var lengthPicker: some View {
        HStack(spacing: 6) {
            Text("Length").foregroundStyle(.secondary)
            Picker("Length", selection: Binding(get: { clip.length }, set: { clip.setLength($0) })) {
                ForEach(ClipModel.lengths, id: \.self) { Text("\(Int($0)) s").tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
        }
        .fixedSize()
        .help("The length of the clip")
    }

    private var loudestPart: some View {
        Button {
            clip.useLoudestPart()
        } label: {
            Label("Loudest Part", systemImage: "waveform.badge.magnifyingglass")
        }
        .fixedSize()
        .help("Moves the clip to the loudest part of the song. This is often the chorus.")
    }

    /// The fades and the audio source, under the lanes.
    private var clipOptions: some View {
        HStack(spacing: 14) {
            Toggle("Fade in", isOn: Binding(get: { clip.fadeIn }, set: { clip.setFadeIn($0) }))
                .fixedSize()
            Toggle("Fade out", isOn: Binding(get: { clip.fadeOut }, set: { clip.setFadeOut($0) }))
                .fixedSize()
            Spacer(minLength: 12)
            if let source = clip.source {
                HStack(spacing: 6) {
                    Image(systemName: "play.rectangle")
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    Text(source.title)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Text("· \(source.channel ?? "YouTube") · \(formatDuration(EditorView.sourceLength(audio: clip.duration, listed: source.durationSeconds)))")
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .fixedSize()
                }
                .font(.callout)
                .help("The audio source: \(source.title). To use another song or video, search in the toolbar.")
                .accessibilityElement(children: .combine)
                .accessibilityLabel("Audio source: \(source.title), \(source.channel ?? "YouTube")")
            }
        }
    }

    private func lane(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        HStack(alignment: .center, spacing: 8) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .frame(width: labelWidth, alignment: .leading)
                .accessibilityHidden(true)
            content()
        }
    }

    private var timeAxis: some View {
        HStack {
            ForEach(0..<5, id: \.self) { i in
                Text(formatDuration(clip.duration * Double(i) / 4))
                if i < 4 { Spacer() }
            }
        }
        .font(.caption)
        .monospacedDigit()
        .foregroundStyle(.secondary)
        .accessibilityHidden(true)
    }
}

/// The synced lyric lines on the time scale of the waveform (issue #70). A drag moves all lines,
/// so they match the singing of this video. A click on a line starts the clip there.
struct LyricLaneView: View {
    var lyrics: LyricsModel
    /// The lines with the lyrics timing, with times from the start of the song.
    var lines: [TimedLyric]
    var duration: Double
    var start: Double
    var end: Double
    var offset: Double
    var playhead: Double?
    /// The new lyrics timing while the pointer drags. `onDragEnd` follows, so one drag is one undo action.
    var onDrag: (Double) -> Void
    var onDragEnd: () -> Void
    var onSelect: (TimedLyric) -> Void
    /// Moves the lyrics in one step, for VoiceOver.
    var onNudge: (Double) -> Void

    /// The lyrics timing when the drag began. Nil when no drag goes on.
    @State private var dragOrigin: Double?
    @Environment(\.editLyrics) private var editLyrics
    @Environment(\.colorScheme) private var colorScheme

    /// The pointer moves this far before a click becomes a drag.
    static let dragDistance: CGFloat = 3

    /// The lyrics timing after a drag of `distance` points on a lane of `width` points.
    static func offset(from origin: Double, dragged distance: CGFloat, width: CGFloat, duration: Double) -> Double {
        guard width > 0 else { return origin }
        return origin + Double(distance / width) * duration
    }

    /// The height of the lane. Without lines it has two lines: the result, then the reason and the button.
    nonisolated static func height(isEmpty: Bool) -> CGFloat { isEmpty ? 48 : 34 }

    /// The opacity of the lines outside the clip. Light mode needs more, so the lines stay visible.
    nonisolated static func neutralOpacity(_ scheme: ColorScheme) -> Double { scheme == .light ? 0.4 : 0.25 }

    var body: some View {
        if lines.isEmpty {
            let text = Self.emptyText(phase: lyrics.phase, lyrics: lyrics.lyrics)
            HStack(spacing: 0) {
                // The result for the clip first, then the reason on its own line, with the
                // button directly after the reason (D9).
                VStack(alignment: .leading, spacing: 2) {
                    Text(text.result)
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        if let reason = text.reason {
                            // The reason tells the user why, so it has the label color (D1).
                            Text(reason)
                                .font(.callout)
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                                .help(reason)
                        }
                        if Self.showsLyricsButton(phase: lyrics.phase) {
                            Button(LyricLinesView.editTitle(lyrics.lyrics), action: editLyrics)
                                .buttonStyle(.bordered)
                                .fixedSize()
                        }
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 6))
        } else {
            lane
        }
    }

    /// True when the empty lane has Add Lyrics… or Edit Lyrics…: not while the lookup goes on.
    nonisolated static func showsLyricsButton(phase: LyricsModel.Phase) -> Bool {
        phase != .searching && phase != .idle
    }

    /// The text of the lane when it has no lines: what the clip gets, and why.
    nonisolated static func emptyText(phase: LyricsModel.Phase, lyrics: SongLyrics?) -> (result: String, reason: String?) {
        let result = "This clip renders without lyrics."
        switch phase {
        case .idle, .searching: return ("Looking for lyrics…", nil)
        case .failed(let message): return (result, message)
        case .done: break
        }
        if lyrics?.hasText == true { return (result, "These lyrics have no times.") }
        if lyrics?.isInstrumental == true { return (result, "LRCLIB lists this song as instrumental.") }
        return (result, "LRCLIB has no synced lyrics for this song.")
    }

    private var lane: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let height = geo.size.height
            let total = max(duration, 0.001)
            let x = { (t: Double) in CGFloat(t / total) * width }

            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 6).fill(.quaternary.opacity(0.5))
                Rectangle()
                    .fill(Color.accentColor.opacity(0.1))
                    .frame(width: max(2, x(end) - x(start)), height: height)
                    .offset(x: x(start))
                ForEach(lines) { line in
                    block(line, x: x(line.start), width: max(3, x(line.end) - x(line.start) - 1), height: height - 8)
                }
                if let playhead {
                    Rectangle()
                        .fill(Color.primary)
                        .frame(width: 2, height: height)
                        .offset(x: x(playhead) - 1)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .contentShape(Rectangle())
            .pointerStyle(dragOrigin == nil ? .grabIdle : .grabActive)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        guard dragOrigin != nil || abs(value.translation.width) >= Self.dragDistance else { return }
                        if dragOrigin == nil { dragOrigin = offset }
                        onDrag(Self.offset(from: dragOrigin ?? offset, dragged: value.translation.width,
                                           width: width, duration: total))
                    }
                    .onEnded { value in
                        if dragOrigin == nil {
                            // A click: the clip starts at the line under the pointer.
                            let time = Double(value.location.x / max(width, 1)) * total
                            if let line = lines.first(where: { time >= $0.start && time < $0.end }) { onSelect(line) }
                        } else {
                            onDragEnd()
                        }
                        dragOrigin = nil
                    }
            )
        }
        .help(Self.laneHelp)
        .accessibilityElement()
        .accessibilityLabel("Lyrics timing")
        .accessibilityValue(LyricLinesView.offsetLabel(offset))
        .accessibilityAdjustableAction { direction in
            onNudge(direction == .increment ? ClipModel.lyricsStep : -ClipModel.lyricsStep)
        }
    }

    private func block(_ line: TimedLyric, x: CGFloat, width: CGFloat, height: CGFloat) -> some View {
        let inside = line.overlaps(start, end)
        let playing = playhead.map { $0 >= line.start && $0 < line.end } ?? false
        let fill: Color = playing ? Color.accentColor.opacity(0.7) : inside ? Color.accentColor.opacity(0.35)
            : Color.secondary.opacity(Self.neutralOpacity(colorScheme))
        return Text(Self.blockLabel(line.text, width: width))
            .font(.caption2)
            .lineLimit(1)
            .foregroundStyle(inside ? .primary : .secondary)
            .padding(.horizontal, 4)
            .frame(width: width, height: height, alignment: .leading)
            .background(fill, in: RoundedRectangle(cornerRadius: 4))
            .clipShape(RoundedRectangle(cornerRadius: 4))
            // The full line, also when the block is too narrow for its text.
            .help(line.text.isEmpty ? Self.laneHelp : "\(line.text)\n\n\(Self.laneHelp)")
            .offset(x: x, y: 4)
    }

    nonisolated static let laneHelp = "Drag to move all lyric lines. Click a line to start the clip there."

    /// A block at least this wide shows its line, cut at the end when it does not fit.
    nonisolated static let cutTextWidth: CGFloat = 60
    /// The space at each side of the text in a block.
    nonisolated static let blockPadding: CGFloat = 4

    /// The text of a lane block of `width` points for the line `text` (issue #144). A block of at
    /// least `cutTextWidth` shows the line, cut at the end when it does not fit. A narrower block
    /// shows whole words only: the words that fit, with "…" when words are left out. When even the
    /// first word does not fit, the block has no text. `measure` gives the width of a text.
    nonisolated static func blockLabel(_ text: String, width: CGFloat,
                                       measure: (String) -> CGFloat = captionWidth) -> String {
        let text = text.trimmingCharacters(in: .whitespaces)
        if width >= cutTextWidth { return text }
        let room = width - 2 * blockPadding
        if measure(text) <= room { return text }
        let words = text.split(whereSeparator: \.isWhitespace)
        var label = ""
        for count in words.indices.dropLast() {
            let candidate = words[...count].joined(separator: " ") + "…"
            guard measure(candidate) <= room else { break }
            label = candidate
        }
        return label
    }

    /// The width of `text` in the font of the lane blocks.
    nonisolated static func captionWidth(_ text: String) -> CGFloat {
        let font = NSFont.preferredFont(forTextStyle: .caption2)
        return ceil((text as NSString).size(withAttributes: [.font: font]).width)
    }
}

// MARK: - Inspector

/// The inspector of the editor window: the look of the video and the lyrics. The controls of
/// the clip window are in the timeline (issue #88).
private struct EditorInspector: View {
    var session: EditorSession
    @Bindable var look: MakeModel
    @Binding var tab: EditorTab

    private var clip: ClipModel { session.clip }

    var body: some View {
        VStack(spacing: 0) {
            Picker("Inspector", selection: $tab) {
                ForEach(EditorTab.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(12)
            Divider()
            switch tab {
            case .look:
                StyleView(style: $look.style, content: session.content, seconds: clip.end - clip.start,
                          templates: look.templates, showsPreview: false, showsLyricStyle: false)
            case .lyrics:
                lyricsTab
            }
        }
    }

    // MARK: Lyrics

    private var lyricsTab: some View {
        VStack(alignment: .leading, spacing: 16) {
            section("Lyric Style") {
                LyricStylePicker(style: $look.style, hasLyrics: !session.clipLines.isEmpty)
            }
            section("Timing") {
                HStack(spacing: 6) {
                    Button("Earlier") { clip.nudgeLyrics(by: -ClipModel.lyricsStep) }
                        .help("Moves all lyric lines 0.5 seconds earlier")
                    Text(LyricLinesView.offsetLabel(clip.lyricsOffset))
                        .monospacedDigit()
                        .frame(minWidth: 92)
                        .accessibilityLabel("Lyrics timing")
                    Button("Later") { clip.nudgeLyrics(by: ClipModel.lyricsStep) }
                        .help("Moves all lyric lines 0.5 seconds later")
                    if clip.lyricsOffset != 0 {
                        Button("Reset") { clip.setLyricsOffset(0) }
                    }
                }
                .disabled(session.lyrics.lyrics?.isSynced != true)
                Text("\(LyricLinesView.stepText(ClipModel.lyricsStep)) Or drag the lyric lane under the waveform. The app keeps the timing for this video.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(4)
            }
            HStack {
                Text("Lines").font(.headline)
                Spacer()
                Button(LyricLinesView.editTitle(session.lyrics.lyrics)) { EditorClipView.editLyrics(session) }
                    .disabled(session.lyrics.phase == .searching || session.lyrics.phase == .idle)
            }
            LyricLinesView(lyrics: session.lyrics, offset: clip.lyricsOffset, start: clip.start, end: clip.end,
                           songEnd: clip.duration, playhead: clip.isPlaying ? clip.playhead : nil,
                           onSelect: { clip.startAtLyric($0.start) },
                           onNudge: { clip.nudgeLyrics(by: $0) },
                           onResetTiming: { clip.setLyricsOffset(0) },
                           onEdit: { EditorClipView.editLyrics(session) },
                           showsHeader: false)
                .frame(maxHeight: .infinity)
        }
        .padding(16)
        // The window takes its minimum height from the content at its smallest width. At a width
        // near zero, each text wraps into many lines and the window grows past the screen.
        .frame(minWidth: 300)
    }

    private func section(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.headline)
            content()
        }
    }
}

// MARK: - New clip requests

extension View {
    /// Opens an editor window for a search from Shortcuts or the Services menu (issue #73).
    /// Each request opens one window only, also when many windows get the notification.
    func opensNewClipRequests() -> some View {
        modifier(NewClipRequests())
    }
}

private struct NewClipRequests: ViewModifier {
    @Environment(\.openWindow) private var openWindow

    func body(content: Content) -> some View {
        content.onReceive(NotificationCenter.default.publisher(for: .startNewClip)) { _ in
            if let text = AppServices.shared.takePendingSearch() {
                openWindow(id: AppInfo.editorWindowID, value: EditorRequest(search: text))
            }
        }
    }
}
