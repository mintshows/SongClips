import SwiftUI

/// Screen 1: find the song and pick the audio source.
struct FindView: View {
    @Bindable var model: FindModel
    var onNext: (SearchSong, SourceResult) -> Void

    var body: some View {
        VStack(spacing: 0) {
            searchBar
                .padding([.horizontal, .top], 20)
                .padding(.bottom, 12)
            if let message = model.errorMessage {
                errorBanner(message)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 12)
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
        .navigationTitle("New clip")
        .task(id: model.selectedSongID) { await model.loadSources() }
    }

    // MARK: Search

    private var searchBar: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
            TextField("Search for a song or an artist, or paste a YouTube link", text: $model.query)
                .textFieldStyle(.plain)
                .font(.title3)
                .onSubmit { model.submit() }
            if model.isSearching {
                ProgressView().controlSize(.small)
            }
            Button("Search") { model.submit() }
                .disabled(model.query.trimmingCharacters(in: .whitespaces).isEmpty)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 10))
    }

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
                            model.hasSearched ? "No songs found" : "Search to see songs",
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
                Text("**\(song.song)** by \(song.artist) · \(source.channel ?? "YouTube") \(formatTime(source.duration))")
                    .lineLimit(1)
                    .foregroundStyle(.secondary)
            } else {
                Text("Select a song and an audio source.")
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                if let song = model.selectedSong, let source = model.selectedSource {
                    onNext(song, source)
                }
            } label: {
                Label("Next: choose the clip", systemImage: "arrow.right")
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .keyboardShortcut(.return, modifiers: .command)
            .disabled(model.selectedSong == nil || model.selectedSource == nil)
        }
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
            Text(formatTime(song.seconds))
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
                if source.best {
                    Text("Best match").font(.caption.bold()).foregroundStyle(.orange)
                }
                if let url = URL(string: source.url) {
                    Link(destination: url) {
                        Image(systemName: "arrow.up.right.square")
                    }
                    .help("Open on YouTube")
                    .accessibilityLabel("Open on YouTube")
                }
            }
            Text([source.channel, formatTime(source.duration)].compactMap { $0 }.joined(separator: " · "))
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

private struct BadgeView: View {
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
        Text(badge.label)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .foregroundStyle(color)
            .background(color.opacity(contrast == .increased ? 0.25 : 0.15), in: Capsule())
            // With Increase Contrast, a border shows the shape of the badge.
            .overlay(Capsule().strokeBorder(contrast == .increased ? color : .clear, lineWidth: 1))
    }
}
