import SwiftUI

/// Shows the lyrics of the song to edit (issue #24): as rows with a time and a lyric for each line,
/// or as LRC text.
struct LyricsSheet: View {
    var model: LyricsModel
    var song: Song
    /// The length of the song, when the song record has none.
    var seconds: Double?
    /// The clip of the editor. The Lines editor marks the rows in the clip and opens at the first
    /// of them. Nil: no marks, and the rows open at the top.
    var clip: ClipRange? = nil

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

    /// A field in a row of the Lines editor.
    private enum RowField: Hashable {
        case time(LyricRow.ID)
        case lyric(LyricRow.ID)
    }

    @Environment(\.dismiss) private var dismiss
    @State private var mode = Mode.text
    /// The text of Text mode. In Lines mode, the rows have the lyrics.
    @State private var text = ""
    @State private var rows = LyricRowsEditor()
    @State private var selection = Set<LyricRow.ID>()
    @State private var replaceWarning: LookUpWarning?
    @FocusState private var isTextFocused: Bool
    @FocusState private var rowField: RowField?

    /// The lyrics as LRC text, in both modes.
    private var currentText: String { mode == .lines ? rows.text : text }
    private var timedLines: Int { LRC.parse(currentText).filter { !$0.text.isEmpty }.count }
    private var isChanged: Bool { !Self.isUnchanged(currentText, saved: model.lyrics?.editableText ?? "") }
    private var isSearching: Bool { model.phase == .searching }

    /// Why Save is not available: a time that the app cannot read. Nil when all times are good.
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

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Lyrics").font(.title2.bold())
                    Text("\(song.title) · \(song.artist)").foregroundStyle(.secondary)
                }
                Spacer()
                Picker("Edit as", selection: Binding(get: { mode }, set: { switchMode(to: $0) })) {
                    Text("Lines").tag(Mode.lines)
                    Text("Text").tag(Mode.text)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                .disabled(isSearching)
                .help("Lines shows a time and a lyric for each line. Text shows the lyrics as text, for example to paste them.")
            }

            Text(origin)
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            // The help and the count are secondary text, set on each text so nothing makes them lighter.
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(mode.helpLines, id: \.self) { line in
                        Text(line).foregroundStyle(.secondary)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer()
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    // What the marks at the start of the Time cells mean (issue #144). Only with marks.
                    if mode == .lines && !clipRows.isEmpty {
                        Label {
                            Text("In this clip").foregroundStyle(.secondary)
                        } icon: {
                            ClipMark(isInClip: true)
                        }
                        .help("The lines with this mark play in the clip.")
                    }
                    Text(timedLines == 0 ? "No times" : "\(timedLines) timed lines")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                .fixedSize()
            }
            .font(.callout)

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

            if let message = model.errorMessage {
                ErrorText(message, symbolColor: .red)
                    .font(.callout)
                    .textSelection(.enabled)
            } else if let unreadableTime {
                ErrorText(unreadableTime)
                    .font(.callout)
            }

            HStack {
                Button {
                    // Text with edits gets a warning first. Without edits, the lookup runs at once.
                    // Undo puts saved lyrics back (issue #67). Text that is not saved yet cannot come back.
                    replaceWarning = Self.lookUpWarning(text: currentText, saved: model.lyrics)
                    if replaceWarning == nil { lookUp() }
                } label: {
                    Label("Look Up Lyrics Again…", systemImage: "arrow.clockwise")
                }
                .disabled(isSearching)
                .help("Gets the lyrics from LRCLIB again.")
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Save") {
                    model.save(editedText: currentText)
                    if model.errorMessage == nil { dismiss() }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!isChanged || isSearching || unreadableTime != nil)
            }
        }
        .padding(20)
        .frame(width: 600, height: 560)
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
            .font(.body.monospaced())
            .focused($isTextFocused)
            .textAreaStyle(isFocused: isTextFocused)
            .accessibilityLabel("Lyrics text")
    }

    /// A row for each line, with a Time field and a Lyric field. The rows load in time order, then
    /// keep the order you give them. The clip plays the lines in time order, so the editor offers
    /// Sort by Time when they are not.
    private var linesEditor: some View {
        let clipRows = clipRows
        return VStack(alignment: .leading, spacing: 0) {
            ScrollViewReader { proxy in
                Table(rows.lyrics.rows, selection: $selection) {
                    TableColumn("Time") { row in
                        HStack(spacing: 4) {
                            // A mark at the leading edge for each line in the clip, as in the Lyrics tab.
                            ClipMark(isInClip: clipRows.contains(row.id))
                                .help(clipRows.contains(row.id) ? "This line is in the clip." : "")
                            TextField("Time", text: field(row.id, \.time), prompt: Text("No time"))
                                .monospacedDigit()
                                .focused($rowField, equals: .time(row.id))
                                .accessibilityLabel("Time")
                            if row.hasUnreadableTime {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .foregroundStyle(.orange)
                                    .help("The app cannot read this time. Write minutes and seconds, for example 1:42.50.")
                                    .accessibilityLabel("The app cannot read this time")
                            }
                        }
                    }
                    .width(min: 80, ideal: 96, max: 120)
                    TableColumn("Lyric") { row in
                        TextField("Lyric", text: field(row.id, \.text), prompt: Text("Empty line"))
                            .focused($rowField, equals: .lyric(row.id))
                            .accessibilityLabel("Lyric")
                            .accessibilityValue(clipRows.contains(row.id) ? "In the clip" : "")
                    }
                }
                .tableStyle(.bordered(alternatesRowBackgrounds: true))
                .textFieldStyle(.plain)
                .contextMenu(forSelectionType: LyricRow.ID.self) { ids in
                    Button("Add Line After") { addRow(after: lastRow(in: ids)) }
                    Button(ids.count > 1 ? "Delete Lines" : "Delete Line", role: .destructive) { deleteRows(ids) }
                        .disabled(ids.isEmpty)
                }
                .onDeleteCommand { deleteRows(selection) }
                .onAppear { scrollToClip(proxy) }
                // The clip comes when the audio is ready, which can be after the sheet opens.
                .onChange(of: clip) { _, _ in scrollToClip(proxy) }
            }

            // The standard button bar at the bottom edge of the table: small square buttons with a
            // divider after each. Add Line adds after the selected line, or at the end.
            HStack(spacing: 0) {
                Button { addRow(after: lastRow(in: selection)) } label: {
                    Image(systemName: "plus").frame(width: 24, height: 22).contentShape(Rectangle())
                }
                .help("Add Line")
                .accessibilityLabel("Add Line")
                Divider()
                Button { deleteRows(selection) } label: {
                    Image(systemName: "minus").frame(width: 24, height: 22).contentShape(Rectangle())
                }
                .disabled(selection.isEmpty)
                .help("Delete Line")
                .accessibilityLabel("Delete Line")
                Divider()
                Spacer()
                if !rows.lyrics.tags.isEmpty {
                    Text("Tags kept: \(rows.lyrics.tags.map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: " "))")
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .foregroundStyle(.secondary)
                        .help("Tags such as [offset:+500] are not lines. Choose Text to change them.")
                }
                if !rows.lyrics.isInTimeOrder {
                    Text("The lines are not in time order.").foregroundStyle(.secondary)
                    Button("Sort by Time") { rows.sortByTime() }
                        .padding(.leading, 6)
                }
            }
            .padding(.trailing, 8)
            .frame(height: 22)
            .buttonStyle(.borderless)
            .font(.callout)
            .background(.background)
            .overlay { ButtonBarBorder().stroke(.separator, lineWidth: 1) }
        }
    }

    /// The rows that play in the clip. Empty without a clip.
    private var clipRows: Set<LyricRow.ID> {
        clip.map { rows.lyrics.clipRows(start: $0.start, end: $0.end, offset: $0.offset, songEnd: $0.songEnd) } ?? []
    }

    /// Scrolls the Lines editor to the first row in the clip, without a change to the selection.
    /// Nothing happens without a clip, or when no row is in the clip.
    private func scrollToClip(_ proxy: ScrollViewProxy) {
        // The row before the first clip row goes to the top, so the table header does not cover
        // the first clip row (issue #144). A fixed row is the same for any table height, where an
        // anchor such as y: 0.1 depends on the height.
        guard let clip, let target = rows.lyrics.scrollTarget(start: clip.start, end: clip.end,
                                                              offset: clip.offset, songEnd: clip.songEnd) else { return }
        // After the first layout, so the table has its rows.
        DispatchQueue.main.async { proxy.scrollTo(target, anchor: .top) }
    }

    /// A binding to a field of the row `id`.
    private func field(_ id: LyricRow.ID, _ key: WritableKeyPath<LyricRow, String>) -> Binding<String> {
        Binding {
            rows.lyrics.rows.first { $0.id == id }?[keyPath: key] ?? ""
        } set: { value in
            if let index = rows.lyrics.rows.firstIndex(where: { $0.id == id }) { rows.lyrics.rows[index][keyPath: key] = value }
        }
    }

    /// The last of the rows `ids`, in the order of the rows.
    private func lastRow(in ids: Set<LyricRow.ID>) -> LyricRow.ID? {
        rows.lyrics.rows.last { ids.contains($0.id) }?.id
    }

    private func addRow(after id: LyricRow.ID?) {
        let new = rows.addRow(after: id)
        selection = [new]
        // The row shows first, then its field can take the focus.
        Task { @MainActor in rowField = .time(new) }
    }

    private func deleteRows(_ ids: Set<LyricRow.ID>) {
        guard !ids.isEmpty else { return }
        let next = rows.deleteRows(ids)
        selection = next.map { [$0] } ?? []
    }

    /// Converts the lyrics to the other mode. `LyricRows` says what each mode keeps.
    private func switchMode(to new: Mode) {
        guard new != mode else { return }
        switch new {
        case .lines:
            rows.load(text: text)
        case .text:
            text = rows.text
            rows.removeUndoActions()
        }
        selection = []
        mode = new
    }

    /// Where the text came from.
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
            selection = []
        }
    }
}

/// The mark at the leading edge of a row in the clip, as in the Lyrics tab. The legend above the
/// table shows the same mark. VoiceOver reads "In the clip" on the Lyric field instead.
private struct ClipMark: View {
    var isInClip: Bool

    var body: some View {
        Capsule()
            .fill(isInClip ? Color.accentColor : .clear)
            .frame(width: 3, height: 14)
            .accessibilityHidden(true)
    }
}

/// The border of a button bar under a bordered table: the left, bottom and right edges. The top
/// edge is the bottom border of the table, so the bar and the table are one box.
private struct ButtonBarBorder: Shape {
    func path(in rect: CGRect) -> Path {
        let box = rect.insetBy(dx: 0.5, dy: 0.5)
        var path = Path()
        path.move(to: CGPoint(x: box.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: box.minX, y: box.maxY))
        path.addLine(to: CGPoint(x: box.maxX, y: box.maxY))
        path.addLine(to: CGPoint(x: box.maxX, y: rect.minY))
        return path
    }
}
