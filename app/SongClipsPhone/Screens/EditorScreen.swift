import SwiftUI

/// The clip editor of the iPhone (#207): the live preview, the waveform with the clip window, the
/// timing controls, a link to the look, and Make Clip. It uses `EditorSession`, as the Mac editor does.
struct EditorScreen: View {
    let session: EditorSession
    let queue: RenderQueue
    var onMade: () -> Void

    @State private var editsLyrics = false

    private var clip: ClipModel { session.clip }

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                ClipFramePreview(content: session.content, style: session.look.style, height: previewHeight,
                                 seconds: clip.phase == .ready ? clip.end - clip.start : clip.length,
                                 clock: clip.isPlaying ? clip.playhead - clip.start : nil)
                    .frame(maxWidth: .infinity)

                switch clip.phase {
                case .loading(let text):
                    HStack {
                        ProgressView()
                        Text(text).foregroundStyle(.secondary)
                    }
                case .downloading(let progress):
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Downloading the song audio…").font(.headline)
                            Spacer()
                            Button("Stop") { clip.cancelDownload() }
                        }
                        ProgressView(value: progress).progressViewStyle(.linear)
                        Text("This happens once per song. You can choose the look now.")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    .padding()
                    .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 12))
                case .stopped:
                    VStack(spacing: 8) {
                        Label("The download is stopped.", systemImage: "stop.circle").font(.headline)
                        Button("Download Again") { Task { await clip.retry() } }
                            .buttonStyle(.borderedProminent)
                    }
                case .failed(let message):
                    VStack(spacing: 8) {
                        Label(message, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
                        Button("Try Again") { Task { await clip.retry() } }
                            .buttonStyle(.borderedProminent)
                    }
                case .ready:
                    TimingControls(clip: clip)
                }

                NavigationLink(value: FindScreen.Route.look(.init(session: session))) {
                    HStack {
                        Label("Look", systemImage: "paintpalette")
                        Spacer()
                        Text(lookSummary).foregroundStyle(.secondary).lineLimit(1)
                        Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                    }
                    .padding()
                    .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 12))
                }
                .tint(.primary)

                lyricsSection
            }
            .padding()
        }
        #if DEBUG
        // Test hook: -SCEditorBottom YES shows the end of the editor, with the lyric lane.
        .defaultScrollAnchor(UserDefaults.standard.bool(forKey: "SCEditorBottom") ? .bottom : .top)
        #endif
        .safeAreaInset(edge: .bottom) {
            Button {
                session.make(in: queue)
                onMade()
            } label: {
                Label("Make Clip", systemImage: "film")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            .disabled(!session.isReady)
            .padding()
            .background(.bar)
        }
        .navigationTitle(clip.target.title)
        .navigationBarTitleDisplayMode(.inline)
        .registersUndo(in: [session.clip, session.lyrics, session.look])
        .task { await clip.prepare() }
        .task { await session.loadLyrics() }
        .task(id: clip.song?.artworkURL) {
            guard let url = clip.song?.artworkURL.flatMap(URL.init(string:)),
                  let (data, _) = try? await URLSession.shared.data(from: url) else { return }
            session.previewArt = UIImage(data: data)
        }
        .task(id: session.look.style.ownImage?.path) {
            guard let own = session.look.style.ownImage else { session.ownImage = nil; return }
            session.ownImage = (own.path, own.load())
        }
        .onDisappear { clip.stop() }
        .sheet(isPresented: $editsLyrics) {
            if let song = clip.song {
                NavigationStack {
                    LyricsScreen(model: session.lyrics, song: song, seconds: clip.source?.durationSeconds,
                                 clip: session.isReady
                                     ? .init(start: clip.start, end: clip.end, offset: clip.lyricsOffset, songEnd: clip.duration)
                                     : nil)
                }
            }
        }
        #if DEBUG
        // Test hook: -SCAutoLyrics YES opens the lyrics editor when the audio is ready.
        .onChange(of: session.isReady) { _, ready in
            if ready, UserDefaults.standard.bool(forKey: "SCAutoLyrics") { editsLyrics = true }
        }
        #endif
    }

    /// The lyric lane: tap a line to start the clip there. The timing moves all lines when the
    /// video has a longer or shorter intro than the album.
    private var lyricsSection: some View {
        let lyrics = session.lyrics
        let isSynced = lyrics.lyrics?.isSynced == true
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Lyrics").font(.headline)
                Spacer()
                Button(LyricLinesView.editTitle(lyrics.lyrics)) { editsLyrics = true }
                    .buttonStyle(.bordered)
                    .disabled(clip.song == nil || lyrics.phase == .searching || lyrics.phase == .idle)
            }
            if isSynced && clip.phase == .ready {
                HStack(spacing: 8) {
                    Button("Earlier", systemImage: "chevron.left") { clip.nudgeLyrics(by: -ClipModel.lyricsStep) }
                        .labelStyle(.iconOnly)
                        .accessibilityLabel("Lyrics earlier")
                    Text(LyricLinesView.offsetLabel(clip.lyricsOffset))
                        .font(.callout.monospacedDigit())
                        .frame(minWidth: 92)
                        .accessibilityLabel("Lyrics timing")
                    Button("Later", systemImage: "chevron.right") { clip.nudgeLyrics(by: ClipModel.lyricsStep) }
                        .labelStyle(.iconOnly)
                        .accessibilityLabel("Lyrics later")
                    if clip.lyricsOffset != 0 {
                        Button("Reset") { clip.setLyricsOffset(0) }
                    }
                    Spacer()
                    Text("Tap a line to start there").font(.caption).foregroundStyle(.secondary)
                }
                .buttonStyle(.bordered)
            }
            LyricLinesView(lyrics: lyrics, offset: clip.lyricsOffset, start: clip.start, end: clip.end,
                           songEnd: clip.duration, playhead: clip.isPlaying ? clip.playhead : nil,
                           onSelect: { clip.startAtLyric($0.start) },
                           onNudge: { clip.nudgeLyrics(by: $0) },
                           onResetTiming: { clip.setLyricsOffset(0) },
                           onEdit: { editsLyrics = true },
                           showsHeader: false)
                .frame(height: 260)
            Text(lyrics.summary).font(.caption).foregroundStyle(.secondary)
        }
    }

    private var previewHeight: CGFloat {
        switch session.look.style.format {
        case .vertical: 340
        case .portrait: 300
        case .square: 260
        case .landscape: 190
        }
    }

    private var lookSummary: String {
        let style = session.look.style
        return "\(style.format.label) · \(style.layout.label)"
    }
}

/// Play, the waveform with the clip window, the start time, the length and the fades.
private struct TimingControls: View {
    let clip: ClipModel

    var body: some View {
        VStack(spacing: 14) {
            WaveformView(waveform: clip.waveform, start: clip.start, length: clip.end - clip.start,
                         playhead: clip.isPlaying ? clip.playhead : nil,
                         onDrag: clip.drag(to:), onDragEnd: clip.endDrag, onSetStart: clip.setStart)
                .frame(height: 72)

            HStack(spacing: 16) {
                Button {
                    clip.togglePlay()
                } label: {
                    Image(systemName: clip.isPlaying ? "stop.fill" : "play.fill")
                        .font(.title2)
                        .frame(width: 52, height: 52)
                        .background(Color.accentColor, in: Circle())
                        .foregroundStyle(.white)
                }
                .accessibilityLabel(clip.isPlaying ? "Stop" : "Play")

                VStack(alignment: .leading, spacing: 2) {
                    Text("Start").font(.caption).foregroundStyle(.secondary)
                    StartField(start: clip.start, onChange: clip.setStart)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("Part of the song").font(.caption).foregroundStyle(.secondary)
                    Text("\(formatTime(clip.start))–\(formatTime(clip.end)) of \(formatDuration(clip.duration))")
                        .font(.callout.monospacedDigit())
                }
                Spacer(minLength: 0)
            }

            Picker("Length", selection: Binding(get: { clip.length }, set: { clip.setLength($0) })) {
                ForEach(ClipModel.lengths, id: \.self) { seconds in
                    Text("\(Int(seconds)) s").tag(seconds)
                }
            }
            .pickerStyle(.segmented)

            HStack {
                Toggle("Fade in", isOn: Binding(get: { clip.fadeIn }, set: { clip.setFadeIn($0) }))
                    .toggleStyle(.button)
                Toggle("Fade out", isOn: Binding(get: { clip.fadeOut }, set: { clip.setFadeOut($0) }))
                    .toggleStyle(.button)
                Spacer()
                Button("Loudest Part", systemImage: "waveform.badge.magnifyingglass") { clip.useLoudestPart() }
                    .buttonStyle(.bordered)
            }
        }
    }
}
