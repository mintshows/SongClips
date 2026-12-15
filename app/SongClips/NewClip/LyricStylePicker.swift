import SwiftUI

/// The lyric styles as buttons, with a note on the lyrics of this part of the song.
struct LyricStylePicker: View {
    @Binding var style: ClipStyle
    /// True when this part of the song has synced lyrics.
    var hasLyrics: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                ForEach(ClipStyle.LyricStyle.allCases) { choice in
                    LyricStyleChip(choice: choice, selected: style.lyrics == choice) { style.lyrics = choice }
                }
            }
            if style.lyrics != .none && !hasLyrics {
                Label("This part of the song has no synced lyrics, so the clip renders without them. Add them in the Lyrics tab.",
                      systemImage: "info.circle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else if style.lyrics != .none {
                Text("Word times are estimates from the line times.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

/// One lyric style, as a button with a small sample.
private struct LyricStyleChip: View {
    var choice: ClipStyle.LyricStyle
    var selected: Bool
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: symbol)
                    .font(.title3)
                    .frame(height: 22)
                Text(choice.label)
                    .font(.caption)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background(selected ? Color.accentColor.opacity(0.18) : Color.secondary.opacity(0.08),
                        in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(selected ? Color.accentColor : .clear, lineWidth: 2))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Lyrics: \(choice.label)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var symbol: String {
        switch choice {
        case .none: "nosign"
        case .line: "text.alignleft"
        case .karaoke: "music.mic"
        case .typewriter: "character.cursor.ibeam"
        case .wordByWord: "textformat.size.larger"
        case .subtitleBar: "captions.bubble"
        }
    }
}
