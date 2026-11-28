import SwiftUI

/// The lyric lines on the Clip screen (issue #25). A click on a line starts the clip there. The
/// lines inside the clip are highlighted, and the line that plays now is bold.
struct LyricLinesView: View {
    var lyrics: LyricsModel
    /// The seconds to add to the lyric times for this source.
    var offset: Double
    var start: Double
    var end: Double
    var songEnd: Double
    /// The play position, while the clip plays.
    var playhead: Double?
    var onSelect: (TimedLyric) -> Void
    var onNudge: (Double) -> Void
    var onResetTiming: () -> Void
    var onEdit: () -> Void
    /// False in the inspector of the editor window (issue #70), which has its own timing controls.
    var showsHeader = true

    /// The height of the visible part of the line list.
    @State private var viewportHeight: CGFloat = 0
    /// The height of all lines, and the top of the first line in the clip, in the list.
    @State private var contentHeight: CGFloat = 0
    @State private var clipTop: CGFloat = 0

    private var lines: [TimedLyric] { lyrics.lines.timed(offset: offset, songEnd: songEnd) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if showsHeader { header }
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(.background, in: RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(.separator))
        }
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 10) {
            Text("Lyrics").font(.headline)
            if lyrics.lyrics?.isSynced == true {
                Text("Click a line to start the clip there").font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if lyrics.lyrics?.isSynced == true { timing }
            Button(Self.editTitle(lyrics.lyrics), action: onEdit)
                .fixedSize()
                .disabled(lyrics.phase == .searching || lyrics.phase == .idle)
        }
    }

    /// Moves the lyrics when the intro of the video is longer or shorter than on the album.
    private var timing: some View {
        HStack(spacing: 6) {
            Text("Lyrics timing").foregroundStyle(.secondary).fixedSize()
            Button("Earlier") { onNudge(-ClipModel.lyricsStep) }
                .fixedSize()
                .help("Moves all lyric lines 0.5 seconds earlier")
            Text(Self.offsetLabel(offset))
                .monospacedDigit()
                .frame(minWidth: 92)
                .accessibilityLabel("Lyrics timing")
                .accessibilityValue(Self.offsetLabel(offset))
            Button("Later") { onNudge(ClipModel.lyricsStep) }
                .fixedSize()
                .help("Moves all lyric lines 0.5 seconds later")
            if offset != 0 {
                Button("Reset", action: onResetTiming).fixedSize()
            }
        }
        .help("Moves all lyric lines, when this video has a longer or shorter intro than the album version. The app keeps the timing for this video.")
    }

    /// "Add Lyrics…" when the song has no lyric text yet. Otherwise "Edit Lyrics…".
    nonisolated static func editTitle(_ lyrics: SongLyrics?) -> String {
        lyrics?.hasText == true ? "Edit Lyrics…" : "Add Lyrics…"
    }

    /// 0.5 -> "Each click moves the lyrics 0.5 s."
    nonisolated static func stepText(_ step: Double) -> String {
        String(format: "Each click moves the lyrics %.1f s.", step)
    }

    /// The empty space under the last line, so that the list can scroll the first line in the clip
    /// to the top, also when the clip is near the end of the song. Then the top row is complete.
    /// No space when all lines fit: the list does not scroll then.
    nonisolated static func bottomSpace(contentHeight: CGFloat, viewportHeight: CGFloat, clipTop: CGFloat) -> CGFloat {
        guard contentHeight > viewportHeight else { return 0 }
        return max(0, (viewportHeight - (contentHeight - clipTop)).rounded(.up))
    }

    /// 0 -> "On time", 1 -> "1.0 s later", -0.5 -> "0.5 s earlier"
    static func offsetLabel(_ offset: Double) -> String {
        if abs(offset) < 0.05 { return "On time" }
        return String(format: "%.1f s %@", abs(offset), offset > 0 ? "later" : "earlier")
    }

    // MARK: Lines

    @ViewBuilder
    private var content: some View {
        if lyrics.phase == .searching || lyrics.phase == .idle {
            ProgressView("Looking for lyrics…")
        } else if let message = lyrics.errorMessage {
            note(message, systemImage: "exclamationmark.triangle")
        } else if let stored = lyrics.lyrics, stored.isSynced {
            lineList
        } else if let stored = lyrics.lyrics, stored.hasText {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    Label("These lyrics have no times. Add a time to each line in Edit Lyrics to use them in the clip.",
                          systemImage: "info.circle")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    Text(stored.plain ?? "").textSelection(.enabled)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        } else if lyrics.lyrics?.isInstrumental == true {
            note("LRCLIB lists this song as instrumental.", systemImage: "music.note")
        } else {
            note("This clip renders without lyrics. LRCLIB has no lyrics for this song. You can type or paste them with Add Lyrics.",
                 systemImage: "text.badge.xmark")
        }
    }

    private func note(_ text: String, systemImage: String) -> some View {
        Label(text, systemImage: systemImage)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .padding()
    }

    private var lineList: some View {
        let lines = self.lines
        let firstInside = lines.first { $0.overlaps(start, end) }?.id
        let firstAfter = Self.firstLineAfterClip(lines, end: end)
        let space = Self.bottomSpace(contentHeight: contentHeight, viewportHeight: viewportHeight, clipTop: clipTop)
        return ScrollViewReader { proxy in
            ScrollView {
                // Not lazy: a lazy stack does not always scroll to a line that it did not draw yet.
                VStack(spacing: 0) {
                    ForEach(lines) { line in
                        if line.id == firstInside {
                            // The header and the first line in the clip scroll to the top together.
                            VStack(alignment: .leading, spacing: 0) {
                                clipHeader
                                row(line)
                            }
                            .id(line.id)
                            .onGeometryChange(for: CGFloat.self) { $0.frame(in: .named(Self.listSpace)).minY } action: {
                                clipTop = $0
                            }
                        } else if line.id == firstAfter {
                            // The lines after the clip end have their own header (D5).
                            VStack(alignment: .leading, spacing: 0) {
                                sectionHeader(Self.afterClipHeaderTitle)
                                row(line)
                            }
                            .id(line.id)
                        } else {
                            row(line).id(line.id)
                        }
                    }
                }
                .padding(.vertical, 4)
                .coordinateSpace(.named(Self.listSpace))
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
                .padding(.bottom, space)
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { viewportHeight = $0 }
            .onAppear {
                // After the first layout, so the list knows the place of the line.
                guard let firstInside else { return }
                DispatchQueue.main.async { proxy.scrollTo(firstInside, anchor: .top) }
            }
            .onChange(of: firstInside) { _, id in
                guard let id else { return }
                withAnimation { proxy.scrollTo(id, anchor: .top) }
            }
            .onChange(of: space) { _, _ in
                // The space under the lines is new, so the first line in the clip can go to the top now.
                guard let firstInside else { return }
                proxy.scrollTo(firstInside, anchor: .top)
            }
        }
    }

    private static let listSpace = "lyricLines"

    /// "In this clip · from 4:30.0": the label over the lines in the clip, with the clip start, so
    /// a line that starts earlier is clearly still in the clip (D6).
    nonisolated static func clipHeaderTitle(start: Double) -> String {
        "In this clip · from \(formatTenths(start))"
    }

    /// The label over the lines after the clip end (D5).
    nonisolated static let afterClipHeaderTitle = "After this clip"

    /// The id of the first line that starts at or after the clip end: the "After this clip" header
    /// is over it. Nil when no line starts after the clip.
    nonisolated static func firstLineAfterClip(_ lines: [TimedLyric], end: Double) -> Int? {
        lines.first { $0.start >= end }?.id
    }

    /// The note of a line that starts before the clip and still shows at the clip start. Nil for other lines.
    nonisolated static func continuesNote(_ line: TimedLyric, start: Double, end: Double) -> String? {
        line.start < start && line.overlaps(start, end) ? "Continues into the clip" : nil
    }

    /// The label over the lines in the clip.
    private var clipHeader: some View {
        sectionHeader(Self.clipHeaderTitle(start: start))
    }

    /// A label over a group of lines: the lines in the clip, or the lines after it.
    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.leading, 12)
            .padding(.top, 6)
            .padding(.bottom, 2)
            .accessibilityAddTraits(.isHeader)
    }

    private func row(_ line: TimedLyric) -> some View {
        let inside = line.overlaps(start, end)
        let playing = playhead.map { $0 >= line.start && $0 < line.end } ?? false
        let note = Self.continuesNote(line, start: start, end: end)
        return Button {
            onSelect(line)
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                // A mark at the leading edge for each line in the clip.
                Capsule()
                    .fill(inside ? Color.accentColor : .clear)
                    .frame(width: 3, height: 14)
                    .alignmentGuide(.firstTextBaseline) { $0[.bottom] - 3 }
                // The system secondary label color at full strength, also on the tint of a row
                // in the clip: no hierarchical or vibrant style that can make it lighter (D1).
                Text(formatTenths(line.start))
                    .font(.callout)
                    .monospacedDigit()
                    .foregroundStyle(Color(nsColor: .secondaryLabelColor))
                    .frame(width: 52, alignment: .trailing)
                VStack(alignment: .leading, spacing: 1) {
                    Text(line.text)
                        .fontWeight(playing ? .bold : .regular)
                        .foregroundStyle(inside ? .primary : .secondary)
                    if let note {
                        Text(note)
                            .font(.caption)
                            .foregroundStyle(Color(nsColor: .secondaryLabelColor))
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 4)
            .padding(.horizontal, 8)
            .background(inside ? Color.accentColor.opacity(playing ? 0.28 : 0.14) : .clear,
                        in: RoundedRectangle(cornerRadius: 4))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 4)
        .help("Starts the clip at this line")
        .accessibilityLabel("\(formatTenths(line.start)), \(line.text)")
        .accessibilityValue(note ?? (inside ? "In the clip" : ""))
        .accessibilityHint("Starts the clip at this line")
    }
}
