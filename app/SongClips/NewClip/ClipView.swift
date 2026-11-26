import SwiftUI

/// Screen 2: choose the part of the song for the clip.
struct ClipView: View {
    @State private var model: ClipModel
    @State private var lyrics: LyricsModel
    @State private var showsLyrics = false
    /// False while a later screen covers this one, so the menu bar does not act on it.
    @State private var isVisible = false
    var onNext: (ClipDraft) -> Void

    init(target: ClipTarget, database: AppDatabase, lyricsClient: LRCLibClient = .app(),
         onNext: @escaping (ClipDraft) -> Void) {
        _model = State(initialValue: ClipModel(target: target, database: database))
        _lyrics = State(initialValue: LyricsModel(songId: target.songId, database: database, client: lyricsClient))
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
        .task(id: model.song?.id) {
            if let song = model.song { await lyrics.load(song: song, seconds: model.source?.durationSeconds) }
        }
        .sheet(isPresented: $showsLyrics) {
            if let song = model.song {
                LyricsSheet(model: lyrics, song: song, seconds: model.source?.durationSeconds)
            }
        }
        #if DEBUG
        // Test hook: -SCAutoMake YES presses Next when the audio is ready.
        .onChange(of: model.phase == .ready) { _, ready in
            if ready, UserDefaults.standard.bool(forKey: "SCAutoMake") { onNext(model.draft) }
        }
        #endif
        .onAppear { isVisible = true }
        .onDisappear {
            isVisible = false
            model.stop()
        }
        .registersUndo(in: [model, lyrics])
        .focusedSceneValue(\.clipScreen, isVisible ? ClipScreenActions(
            model: model,
            editLyrics: { if model.song != nil { showsLyrics = true } },
            next: {
                model.stop()
                onNext(model.draft)
            }) : nil)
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
                         playhead: model.isPlaying ? model.playhead : nil,
                         onDrag: { model.drag(to: $0) }, onDragEnd: { model.endDrag() },
                         onSetStart: { model.setStart($0) })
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
                        StartField(start: model.start) { model.setStart($0) }
                        Button("+1 s") { model.nudge(by: 1) }
                            .fixedSize()
                            .accessibilityLabel("Start 1 second later")
                    }
                }
                control("Fades") {
                    HStack(spacing: 12) {
                        Toggle("Fade in", isOn: Binding(get: { model.fadeIn }, set: { model.setFadeIn($0) })).fixedSize()
                        Toggle("Fade out", isOn: Binding(get: { model.fadeOut }, set: { model.setFadeOut($0) })).fixedSize()
                    }
                }
                Spacer(minLength: 0)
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
                Spacer()
                Button {
                    model.useLoudestPart()
                } label: {
                    Label("Loudest part", systemImage: "waveform.badge.magnifyingglass")
                }
                .fixedSize()
                .help("Moves the clip to the loudest part of the song. This is often the chorus.")
            }

            LyricLinesView(lyrics: lyrics, offset: model.lyricsOffset, start: model.start, end: model.end,
                           songEnd: model.duration, playhead: model.isPlaying ? model.playhead : nil) { line in
                model.startAtLyric(line.start)
            } onNudge: { seconds in
                model.nudgeLyrics(by: seconds)
            } onResetTiming: {
                model.setLyricsOffset(0)
            } onEdit: {
                showsLyrics = true
            }
            .frame(minHeight: 110, maxHeight: .infinity)

            if let message = model.lyricsOffsetError {
                Label(message, systemImage: "exclamationmark.triangle").foregroundStyle(.red).font(.callout)
            }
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

/// The start time as text you can edit. Return applies it; a time the app cannot read beeps.
private struct StartField: View {
    var start: Double
    var onChange: (Double) -> Void

    @State private var text = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        TextField("Start", text: $text)
            .labelsHidden()
            .font(.title3.bold())
            .monospacedDigit()
            .multilineTextAlignment(.center)
            .frame(width: 84)
            .focused($isFocused)
            .help("Type a start time, for example 1:42, 1:42.5 or 102, then press Return.")
            .accessibilityLabel("Start time")
            .onAppear { text = formatTenths(start) }
            .onChange(of: start) { _, value in text = formatTenths(value) }
            .onChange(of: isFocused) { _, focused in
                if !focused { apply() }
            }
            .onSubmit { apply() }
            .onExitCommand {
                text = formatTenths(start)
                isFocused = false
            }
    }

    private func apply() {
        let typed = parseTimestamp(text)
        if typed == nil { NSSound.beep() }
        // Show the current start now. When the model changes it (it can clamp the time),
        // onChange(of: start) shows the new value.
        text = formatTenths(start)
        if let typed { onChange(typed) }
    }
}

/// "1:42", "1:42.5", "1:01:42", "102", "102.5", "1m42s", "1m" or "42s" -> seconds. Nil for other text.
func parseTimestamp(_ text: String) -> Double? {
    let text = text.trimmingCharacters(in: .whitespaces).lowercased()
    guard !text.isEmpty else { return nil }
    if text.contains("m") || text.contains("h") || text.hasSuffix("s") {
        guard let match = text.wholeMatch(of: /(?:(\d+)h)?(?:(\d+)m)?(?:(\d+(?:\.\d+)?)s)?/),
              match.1 != nil || match.2 != nil || match.3 != nil else { return nil }
        let hours = match.1.flatMap { Double($0) } ?? 0
        let minutes = match.2.flatMap { Double($0) } ?? 0
        let seconds = match.3.flatMap { Double($0) } ?? 0
        return hours * 3600 + minutes * 60 + seconds
    }
    let parts = text.split(separator: ":", omittingEmptySubsequences: false)
    guard (1...3).contains(parts.count) else { return nil }
    var total = 0.0
    for (index, part) in parts.enumerated() {
        let isLast = index == parts.count - 1
        guard !part.isEmpty, part.allSatisfy({ $0.isNumber || (isLast && $0 == ".") }),
              let value = Double(part), value >= 0 else { return nil }
        // Minutes and seconds after a colon must be below 60.
        if index > 0, value >= 60 { return nil }
        total = total * 60 + value
    }
    return total
}

/// 101.5 -> "1:41.5"
func formatTenths(_ seconds: Double) -> String {
    let tenths = Int((max(0, seconds) * 10).rounded())
    return String(format: "%d:%02d.%d", tenths / 600, (tenths / 10) % 60, tenths % 10)
}
