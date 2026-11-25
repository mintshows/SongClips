import SwiftUI

/// Screen 2: choose the part of the song for the clip.
struct ClipView: View {
    @State private var model: ClipModel
    var onNext: (ClipDraft) -> Void

    init(target: ClipTarget, database: AppDatabase, onNext: @escaping (ClipDraft) -> Void) {
        _model = State(initialValue: ClipModel(target: target, database: database))
        self.onNext = onNext
    }

    var body: some View {
        VStack(spacing: 0) {
            header
                .padding(20)
            Divider()
            Group {
                switch model.phase {
                case .loading(let message):
                    ProgressView(message).frame(maxWidth: .infinity, maxHeight: .infinity)
                case .downloading(let progress):
                    downloading(progress)
                case .failed(let message):
                    ContentUnavailableView {
                        Label("The audio is not available", systemImage: "exclamationmark.triangle")
                    } description: {
                        Text(message).textSelection(.enabled)
                    } actions: {
                        Button("Try again") { Task { await model.retry() } }
                    }
                case .ready:
                    editor
                }
            }
            Divider()
            footer
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
        }
        .navigationTitle("Choose the clip")
        .task { await model.prepare() }
        #if DEBUG
        // Test hook: -SCAutoMake YES presses Next when the audio is ready.
        .onChange(of: model.phase == .ready) { _, ready in
            if ready, UserDefaults.standard.bool(forKey: "SCAutoMake") { onNext(model.draft) }
        }
        #endif
        .onDisappear { model.stop() }
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 14) {
            AsyncImage(url: model.song?.artworkURL.flatMap(URL.init(string:))) { image in
                image.resizable().aspectRatio(contentMode: .fill)
            } placeholder: {
                RoundedRectangle(cornerRadius: 6).fill(.quaternary)
            }
            .frame(width: 56, height: 56)
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 3) {
                Text(model.target.title).font(.title3.bold())
                Text(model.target.artist).foregroundStyle(.secondary)
            }
            Spacer()
            if let source = model.source {
                VStack(alignment: .trailing, spacing: 3) {
                    Text("Audio source").font(.caption).foregroundStyle(.secondary)
                    Text("\(source.channel ?? "YouTube") · \(formatTime(source.durationSeconds))")
                        .font(.callout)
                }
            }
        }
    }

    private func downloading(_ progress: Double?) -> some View {
        VStack(spacing: 12) {
            if let progress {
                ProgressView(value: progress).frame(width: 280)
            } else {
                ProgressView()
            }
            Text("Downloading the song audio…")
            Text("This happens once per song. The app keeps the audio for later clips.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: Editor

    private var editor: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text("Clip window").font(.headline)
                Text("Drag the window, or click the waveform to start there")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Text("\(formatTenths(model.start)) to \(formatTenths(model.end)) · \(Int((model.end - model.start).rounded())) s")
                    .monospacedDigit()
            }

            WaveformView(waveform: model.waveform, start: model.start, length: model.length,
                         playhead: model.isPlaying ? model.playhead : nil) { model.setStart($0) }
                .frame(height: 140)

            timeAxis

            HStack(alignment: .bottom, spacing: 24) {
                control("Length") {
                    Picker("Length", selection: Binding(get: { model.length }, set: { model.setLength($0) })) {
                        ForEach(ClipModel.lengths, id: \.self) { Text("\(Int($0)) s").tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 180)
                }
                control("Start") {
                    HStack(spacing: 6) {
                        Button("−1 s") { model.nudge(by: -1) }
                            .fixedSize()
                            .accessibilityLabel("Start 1 second earlier")
                        Text(formatTenths(model.start))
                            .font(.title3.bold())
                            .monospacedDigit()
                            .frame(minWidth: 64)
                        Button("+1 s") { model.nudge(by: 1) }
                            .fixedSize()
                            .accessibilityLabel("Start 1 second later")
                    }
                }
                control("Fades") {
                    HStack(spacing: 12) {
                        Toggle("Fade in", isOn: $model.fadeIn)
                        Toggle("Fade out", isOn: $model.fadeOut)
                    }
                }
                Spacer()
                Button("Loudest part") { model.useLoudestPart() }
                    .help("Moves the clip to the loudest part of the song. This is often the chorus.")
            }

            HStack(spacing: 12) {
                Button {
                    model.togglePlay()
                } label: {
                    Label(model.isPlaying ? "Pause" : "Play the clip",
                          systemImage: model.isPlaying ? "pause.fill" : "play.fill")
                        .frame(minWidth: 120)
                }
                .controlSize(.large)
                .keyboardShortcut(.space, modifiers: [])
                Text("\(formatTime(model.isPlaying ? model.playhead - model.start : 0)) / \(formatTime(model.end - model.start))")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                Text("Space bar plays and stops").font(.caption).foregroundStyle(.tertiary)
            }
            Spacer(minLength: 0)
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private var timeAxis: some View {
        HStack {
            ForEach(0..<5, id: \.self) { i in
                Text(formatTime(model.duration * Double(i) / 4))
                if i < 4 { Spacer() }
            }
        }
        .font(.caption)
        .monospacedDigit()
        .foregroundStyle(.secondary)
        .accessibilityHidden(true)
    }

    private func control<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            content()
        }
    }

    // MARK: Footer

    private var footer: some View {
        HStack {
            if model.phase == .ready {
                Text("\(formatTenths(model.start)) to \(formatTenths(model.end))\(model.fadeIn || model.fadeOut ? " · with fades" : "")")
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                model.stop()
                onNext(model.draft)
            } label: {
                Label("Next: make the clip", systemImage: "arrow.right")
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .keyboardShortcut(.return, modifiers: .command)
            .disabled(model.phase != .ready)
        }
    }
}

/// 101.5 -> "1:41.5"
func formatTenths(_ seconds: Double) -> String {
    let tenths = Int((max(0, seconds) * 10).rounded())
    return String(format: "%d:%02d.%d", tenths / 600, (tenths / 10) % 60, tenths % 10)
}
