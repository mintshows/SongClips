import SwiftUI

/// The search results of the editor window (issue #70): the songs and the audio sources. The
/// search field is in the toolbar of the window.
struct FindView: View {
    @Bindable var model: FindModel
    var onNext: (SearchSong, SourceResult) -> Void
    /// Goes back to the clip in the window, when the window has a clip. Nil hides the button.
    var onCancel: (() -> Void)?
    /// True when the inspector shows. Then Use This Audio is in the inspector (D2), and the footer
    /// does not have it. When the inspector is hidden, the footer has the button.
    var inspectorShowsUseButton = true

    var body: some View {
        VStack(spacing: 0) {
            if let message = model.errorMessage {
                errorBanner(message)
                    .padding([.horizontal, .top], 20)
            }
            HStack(alignment: .top, spacing: 0) {
                songsColumn
                    .frame(minWidth: 300, maxWidth: .infinity)
                Divider()
                sourcesColumn
                    .frame(minWidth: 340, maxWidth: .infinity)
            }
            Divider()
            footer
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
        }
        .task(id: model.selectedSongID) { await model.loadSources() }
    }

    // MARK: Search

    private func errorBanner(_ message: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
            Text(message)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button("Dismiss") { model.errorMessage = nil }
                .buttonStyle(.borderless)
        }
        .padding(12)
        .background(.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
    }

    // MARK: Songs

    private var songsColumn: some View {
        VStack(alignment: .leading, spacing: 0) {
            ColumnHeader(title: "Songs", caption: "From the Apple Music catalog")
            if model.songs.isEmpty {
                placeholder(model.isSearching ? "Searching…" :
                            model.hasSearched ? "No songs found" : "Type a song, an artist or a YouTube link in the search field",
                            systemImage: "music.note")
            } else {
                List(model.songs, selection: $model.selectedSongID) { song in
                    SongRow(song: song)
                }
            }
        }
    }

    // MARK: Sources

    private var sourcesColumn: some View {
        VStack(alignment: .leading, spacing: 0) {
            ColumnHeader(title: "Audio source",
                         caption: "YouTube results, ranked: studio audio first, live and covers last")
            if model.isLoadingSources {
                placeholder("Searching YouTube…", systemImage: "play.rectangle", showsProgress: true)
            } else if model.sources.isEmpty {
                placeholder(model.selectedSong == nil ? "Select a song" : "No sources found",
                            systemImage: "play.rectangle")
            } else {
                List(model.sources, selection: $model.selectedSourceID) { source in
                    SourceRow(source: source)
                }
            }
        }
    }

    private func placeholder(_ text: String, systemImage: String, showsProgress: Bool = false) -> some View {
        VStack(spacing: 10) {
            if showsProgress {
                ProgressView()
            } else {
                Image(systemName: systemImage)
                    .font(.largeTitle)
                    .foregroundStyle(.tertiary)
            }
            Text(text)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: Footer

    private var footer: some View {
        HStack(spacing: 12) {
            if let song = model.selectedSong, let source = model.selectedSource {
                Text("**\(song.song)** by \(song.artist) · \(source.channel ?? "YouTube") \(formatDuration(source.duration))")
                    .lineLimit(1)
                    .foregroundStyle(.secondary)
            } else {
                Text("Select a song and an audio source.")
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if let onCancel {
                Button("Back to the Clip", action: onCancel)
                    .controlSize(.large)
                    .keyboardShortcut(.cancelAction)
            }
            // One primary action (D2): the button is in the inspector while the inspector shows.
            if !inspectorShowsUseButton {
                UseAudioButton(model: model, hasClip: onCancel != nil, onNext: onNext)
                    .controlSize(.large)
            }
        }
    }
}

/// Use This Audio: opens the clip editor with the selected song and audio source. It is the default
/// button of the search step, so Return uses the audio. While the search field has text that is not
/// searched yet, Return searches, so the button has no shortcut then.
struct UseAudioButton: View {
    var model: FindModel
    var hasClip: Bool
    var onNext: (SearchSong, SourceResult) -> Void

    var body: some View {
        Button {
            if let song = model.selectedSong, let source = model.selectedSource {
                onNext(song, source)
            }
        } label: {
            Label(FindView.useButtonTitle(hasClip: hasClip), systemImage: "arrow.right")
        }
        .buttonStyle(.borderedProminent)
        .keyboardShortcut(FindView.returnUsesAudio(query: model.query, searched: model.searchedQuery)
                          ? .defaultAction : nil)
        .disabled(model.selectedSong == nil || model.selectedSource == nil)
        .help("Opens the clip editor with this song and this audio source (↩)")
    }
}

private struct ColumnHeader: View {
    var title: String
    var caption: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.headline)
            Text(caption).font(.caption).foregroundStyle(.secondary)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
    }
}

private struct SongRow: View {
    var song: SearchSong

    var body: some View {
        HStack(spacing: 12) {
            AsyncImage(url: song.artworkURL) { image in
                image.resizable().aspectRatio(contentMode: .fill)
            } placeholder: {
                RoundedRectangle(cornerRadius: 6).fill(.quaternary)
                    .overlay(Image(systemName: "music.note").foregroundStyle(.secondary))
            }
            .frame(width: 48, height: 48)
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 3) {
                Text(song.song).font(.headline).lineLimit(1)
                Text(song.details).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 8)
            Text(formatDuration(song.seconds))
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
    }
}

private struct SourceRow: View {
    var source: SourceResult

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline) {
                Text(source.displayTitle).font(.headline).lineLimit(2)
                Spacer(minLength: 8)
                if source.best { BestMatchLabel() }
                if let url = URL(string: source.url) {
                    Link(destination: url) {
                        Image(systemName: "arrow.up.right.square")
                    }
                    .help("Open on YouTube")
                    .accessibilityLabel("Open on YouTube")
                }
            }
            Text(FindView.sourceDetails(source))
                .font(.subheadline)
                .foregroundStyle(.secondary)
            if !source.badges.isEmpty {
                HStack(spacing: 6) {
                    ForEach(source.badges, id: \.self) { BadgeView(badge: $0) }
                }
            }
        }
        .padding(.vertical, 4)
    }
}

/// The "Best match" mark of the source that the ranking puts first.
struct BestMatchLabel: View {
    var body: some View {
        // The color is on the symbol only, so the text stays readable.
        Label {
            Text("Best match").foregroundStyle(.secondary)
        } icon: {
            Image(systemName: "star.fill").foregroundStyle(.orange)
        }
        .font(.caption.weight(.semibold))
    }
}

/// The selected audio source in the inspector of the search step (S05), with the Use This Audio
/// button directly under it (D2).
struct SourceSummaryView: View {
    var model: FindModel
    var song: SearchSong
    var source: SourceResult
    /// True when the window has a clip. Then the button is Use This Audio Instead.
    var hasClip = false
    var onNext: (SearchSong, SourceResult) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Audio Source").font(.headline)
            VStack(alignment: .leading, spacing: 6) {
                Text(source.displayTitle)
                    .font(.title3.weight(.semibold))
                    .lineLimit(3)
                    .textSelection(.enabled)
                Text("For \(song.song) by \(song.artist)")
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            VStack(alignment: .leading, spacing: 6) {
                LabeledContent("Uploader", value: source.channel ?? "YouTube")
                if source.duration != nil {
                    LabeledContent("Length") {
                        Text(formatDuration(source.duration)).monospacedDigit()
                    }
                }
            }
            if source.best || !source.badges.isEmpty {
                HStack(spacing: 6) {
                    if source.best { BestMatchLabel() }
                    ForEach(source.badges, id: \.self) { BadgeView(badge: $0) }
                }
            }
            // Directly under the summary, so the action is next to the source that it uses.
            UseAudioButton(model: model, hasClip: hasClip, onNext: onNext)
                .controlSize(.large)
                .padding(.top, 4)
            Spacer(minLength: 0)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

extension FindView {
    /// What the inspector shows in the search step (S05).
    enum InspectorStep: Equatable {
        /// No song is selected yet.
        case noSong
        /// A song is selected, but none of its audio sources.
        case chooseSource
        /// A song and an audio source are selected: Use This Audio is the next step.
        case useSource
    }

    nonisolated static func inspectorStep(hasSong: Bool, hasSource: Bool) -> InspectorStep {
        guard hasSong else { return .noSong }
        return hasSource ? .useSource : .chooseSource
    }

    /// The title of the Use This Audio button. With a clip in the window, the audio replaces its audio.
    nonisolated static func useButtonTitle(hasClip: Bool) -> String {
        hasClip ? "Use This Audio Instead" : "Use This Audio"
    }

    /// True when Return can use the selected audio. When the search field has new text that is
    /// not searched yet, Return starts the search instead.
    nonisolated static func returnUsesAudio(query: String, searched: String?) -> Bool {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty || text == searched
    }

    /// "Channel · 3:45". A part that the source does not have is left out.
    nonisolated static func sourceDetails(_ source: SourceResult) -> String {
        [source.channel, formatDuration(source.duration)]
            .compactMap { $0 }
            .filter { !$0.isEmpty }
            .joined(separator: " · ")
    }
}

/// A ranking badge of an audio source, for example "Official" or "Live".
struct BadgeView: View {
    var badge: SourceResult.Badge
    @Environment(\.colorSchemeContrast) private var contrast

    private var color: Color {
        switch badge.kind {
        case .good: .blue
        case .warn: .orange
        case .plain: .secondary
        }
    }

    var body: some View {
        // The text uses the label color. The tint of the capsule gives the kind of the badge.
        Text(badge.label)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .foregroundStyle(.primary)
            .background(color.opacity(contrast == .increased ? 0.25 : 0.15), in: Capsule())
            // With Increase Contrast, a border shows the shape of the badge.
            .overlay(Capsule().strokeBorder(contrast == .increased ? color : .clear, lineWidth: 1))
    }
}
