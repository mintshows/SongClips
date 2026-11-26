import SwiftUI

/// Shows the lyrics of the song as text you can edit (issue #24).
struct LyricsSheet: View {
    var model: LyricsModel
    var song: Song
    /// The length of the song, when the song record has none.
    var seconds: Double?

    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var askToReplace = false

    private var timedLines: Int { LRC.parse(text).filter { !$0.text.isEmpty }.count }
    private var isChanged: Bool { text != (model.lyrics?.editableText ?? "") }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Lyrics").font(.title2.bold())
                Text("\(song.title) · \(song.artist)").foregroundStyle(.secondary)
            }

            Text(origin)
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            TextEditor(text: $text)
                .font(.body.monospaced())
                .scrollContentBackground(.hidden)
                .padding(6)
                .background(.background, in: RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(.separator))
                .overlay {
                    if model.phase == .searching { ProgressView("Looking up the lyrics on LRCLIB…") }
                }
                .disabled(model.phase == .searching)
                .accessibilityLabel("Lyrics text")

            HStack(alignment: .firstTextBaseline) {
                Text("A line can start with its time, for example [01:42.50]. Lines with times give synced lyrics.")
                Spacer()
                Text(timedLines == 0 ? "No times" : "\(timedLines) timed lines").monospacedDigit()
            }
            .font(.caption)
            .foregroundStyle(.secondary)

            if let message = model.errorMessage {
                Label(message, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.red)
                    .font(.callout)
                    .textSelection(.enabled)
            }

            HStack {
                Button {
                    // Undo puts saved lyrics back (issue #67). Text that is not saved yet cannot come back.
                    if isChanged { askToReplace = true } else { lookUp() }
                } label: {
                    Label("Look Up Again", systemImage: "arrow.clockwise")
                }
                .disabled(model.phase == .searching)
                .help("Gets the lyrics from LRCLIB again.")
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Save") {
                    model.save(editedText: text)
                    if model.errorMessage == nil { dismiss() }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!isChanged || model.phase == .searching)
            }
        }
        .padding(20)
        .frame(width: 600, height: 560)
        .onAppear { text = model.lyrics?.editableText ?? "" }
        .confirmationDialog("Replace your text with the lyrics from LRCLIB?", isPresented: $askToReplace) {
            Button("Replace") { lookUp() }
        } message: {
            Text("The changes that you did not save are not kept.")
        }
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
        Task {
            await model.lookUp(song: song, seconds: seconds)
            text = model.lyrics?.editableText ?? text
        }
    }
}
