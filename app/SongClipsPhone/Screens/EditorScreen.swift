import SwiftUI

/// The clip editor of the iPhone (#207): the live preview, the waveform with the clip window, the
/// timing controls, a link to the look, and Make Clip. It uses `EditorSession`, as the Mac editor does.
struct EditorScreen: View {
    let session: EditorSession
    let queue: RenderQueue
    var onMade: () -> Void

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

                HStack {
                    Image(systemName: "text.quote").foregroundStyle(.secondary)
                    Text(session.lyrics.summary).font(.callout).foregroundStyle(.secondary)
                    Spacer()
                }
                .padding(.horizontal, 4)
            }
            .padding()
        }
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
        .onDisappear { clip.stop() }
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
