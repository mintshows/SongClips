import SwiftUI

/// Edits the lyrics of the song on the iPhone (#211): as rows with a time and a lyric for each
/// line, or as LRC text. It uses the models and the rules of the Mac sheet (`LyricsEditing`).
struct LyricsScreen: View {
    var model: LyricsModel
    var song: Song
    /// The length of the song, when the song record has none.
    var seconds: Double?
    /// The clip of the editor. The rows in the clip get a mark.
    var clip: LyricsEditing.ClipRange?

    typealias Mode = LyricsEditing.Mode

    @Environment(\.dismiss) private var dismiss
    @State private var mode = Mode.text
    @State private var text = ""
    @State private var rows = LyricRowsEditor()
    @State private var replaceWarning: LyricsEditing.LookUpWarning?

    private var currentText: String { mode == .lines ? rows.text : text }
    private var isChanged: Bool { !LyricsEditing.isUnchanged(currentText, saved: model.lyrics?.editableText ?? "") }
    private var isSearching: Bool { model.phase == .searching }

    private var unreadableTime: String? {
        if mode == .lines {
            return rows.lyrics.firstUnreadableRow.map {
                "The app cannot read the time in line \($0). Write minutes and seconds, for example 1:42.50."
            }
        }
        return LyricRows.unreadableTimeLines(in: text).first.map {
            "The app cannot read the time in line \($0). Write minutes and seconds, for example [01:42.50]."
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                Picker("Edit as", selection: Binding(get: { mode }, set: { switchMode(to: $0) })) {
                    Text("Lines").tag(Mode.lines)
                    Text("Text").tag(Mode.text)
                }
                .pickerStyle(.segmented)
                .disabled(isSearching)
                Text(origin)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(alignment: .firstTextBaseline) {
                    Text(mode == .lines ? "Tap a time or a line to edit it. Times look like 1:42.50. Swipe a line to add or delete."
                                        : "A line can start with its time, for example [01:42.50].")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    Button("Look Up Again", systemImage: "arrow.clockwise") {
                        replaceWarning = LyricsEditing.lookUpWarning(text: currentText, saved: model.lyrics)
                        if replaceWarning == nil { lookUp() }
                    }
                    .font(.footnote)
                    .buttonStyle(.bordered)
                    .disabled(isSearching)
                }
                if let message = model.errorMessage {
                    ErrorText(message, symbolColor: .red).font(.footnote)
                } else if let unreadableTime {
                    ErrorText(unreadableTime).font(.footnote)
                }
            }
            .padding([.horizontal, .top])
            .padding(.bottom, 8)

            Group {
                switch mode {
                case .lines: linesEditor
                case .text: textEditor
                }
            }
            .overlay {
                if isSearching { ProgressView("Looking up the lyrics on LRCLIB…") }
            }
            .disabled(isSearching)
        }
        .navigationTitle("Lyrics")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") { dismiss() }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") {
                    model.save(editedText: currentText)
                    if model.errorMessage == nil { dismiss() }
                }
                .disabled(!isChanged || isSearching || unreadableTime != nil)
            }
        }
        .registersUndo(in: [rows])
        .onAppear {
            text = model.lyrics?.editableText ?? ""
            mode = Mode.preferred(for: text)
            if mode == .lines { rows.load(text: text) }
        }
        .alert("Replace your text with the lyrics from LRCLIB?",
               isPresented: Binding(get: { replaceWarning != nil }, set: { if !$0 { replaceWarning = nil } }),
               presenting: replaceWarning) { _ in
            Button("Replace", role: .destructive) { lookUp() }
            Button("Cancel", role: .cancel) {}
        } message: { warning in
            Text(warning.message)
        }
    }

    private var textEditor: some View {
        TextEditor(text: $text)
            .font(.callout.monospaced())
            .autocorrectionDisabled()
            .padding(.horizontal, 12)
            .accessibilityLabel("Lyrics text")
    }

    /// A row for each line. Swipe a row to delete it.
    private var linesEditor: some View {
        let clipRows = clipRows
        return ScrollViewReader { proxy in
            List {
                Section {
                    ForEach(rows.lyrics.rows) { row in
                        HStack(spacing: 8) {
                            Capsule()
                                .fill(clipRows.contains(row.id) ? Color.accentColor : .clear)
                                .frame(width: 3, height: 18)
                                .accessibilityHidden(true)
                            TextField("Time", text: field(row.id, \.time), prompt: Text("No time"))
                                .font(.callout.monospacedDigit())
                                .keyboardType(.numbersAndPunctuation)
                                .frame(width: 66)
                                .accessibilityLabel("Time")
                            if row.hasUnreadableTime {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .foregroundStyle(.orange)
                                    .accessibilityLabel("The app cannot read this time")
                            }
                            TextField("Lyric", text: field(row.id, \.text), prompt: Text("Empty line"), axis: .vertical)
                                .accessibilityLabel("Lyric")
                                .accessibilityValue(clipRows.contains(row.id) ? "In the clip" : "")
                        }
                        .id(row.id)
                        .swipeActions(edge: .leading) {
                            Button("Add Line After", systemImage: "plus") { rows.addRow(after: row.id) }
                                .tint(.accentColor)
                        }
                    }
                    .onDelete { offsets in
                        let ids = Set(offsets.map { rows.lyrics.rows[$0].id })
                        rows.deleteRows(ids)
                    }
                } footer: {
                    VStack(alignment: .leading, spacing: 8) {
                        Button("Add Line", systemImage: "plus") { rows.addRow(after: rows.lyrics.rows.last?.id) }
                        if !rows.lyrics.isInTimeOrder {
                            HStack {
                                Text("The lines are not in time order.")
                                Button("Sort by Time") { rows.sortByTime() }
                            }
                        }
                        if !rows.lyrics.tags.isEmpty {
                            Text("Tags kept: \(rows.lyrics.tags.map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: " ")). Choose Text to change them.")
                        }
                    }
                    .padding(.top, 4)
                }
            }
            .listStyle(.plain)
            .scrollDismissesKeyboard(.interactively)
            .onAppear { scrollToClip(proxy) }
            .onChange(of: clip) { _, _ in scrollToClip(proxy) }
        }
    }

    private var clipRows: Set<LyricRow.ID> {
        clip.map { rows.lyrics.clipRows(start: $0.start, end: $0.end, offset: $0.offset, songEnd: $0.songEnd) } ?? []
    }

    private func scrollToClip(_ proxy: ScrollViewProxy) {
        guard let clip, let target = rows.lyrics.scrollTarget(start: clip.start, end: clip.end,
                                                              offset: clip.offset, songEnd: clip.songEnd) else { return }
        DispatchQueue.main.async { proxy.scrollTo(target, anchor: .top) }
    }

    private func field(_ id: LyricRow.ID, _ key: WritableKeyPath<LyricRow, String>) -> Binding<String> {
        Binding {
            rows.lyrics.rows.first { $0.id == id }?[keyPath: key] ?? ""
        } set: { value in
            if let index = rows.lyrics.rows.firstIndex(where: { $0.id == id }) { rows.lyrics.rows[index][keyPath: key] = value }
        }
    }

    private func switchMode(to new: Mode) {
        guard new != mode else { return }
        switch new {
        case .lines:
            rows.load(text: text)
        case .text:
            text = rows.text
            rows.removeUndoActions()
        }
        mode = new
    }

    private var origin: String {
        guard let lyrics = model.lyrics else { return "Type or paste the lyrics." }
        if lyrics.isEdited { return "You edited these lyrics. The app keeps your text for this song." }
        if lyrics.isSynced { return "Synced lyrics from LRCLIB (lrclib.net). You can correct the text and the times." }
        if lyrics.hasText { return "Lyrics from LRCLIB (lrclib.net), without times. You can add a time to each line." }
        if lyrics.isInstrumental { return "LRCLIB lists this song as instrumental. You can type lyrics if it has some." }
        return "LRCLIB has no lyrics for this song. You can type or paste them."
    }

    private func lookUp() {
        let current = currentText
        Task {
            await model.lookUp(song: song, seconds: seconds)
            text = model.lyrics?.editableText ?? current
            if mode == .lines { rows.load(text: text) }
        }
    }
}
