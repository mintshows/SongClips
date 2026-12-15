import SwiftUI

/// The New Clip tab (#207): find a song, choose its audio source, then edit the clip.
/// It uses `FindModel` and `EditorSession`, the models of the Mac editor window.
struct FindScreen: View {
    let database: AppDatabase
    let queue: RenderQueue
    /// Called after Make Clip.
    var onMade: () -> Void

    enum Route: Hashable {
        case sources
        case editor(SessionRoute)
        case look(SessionRoute)
    }

    /// The editor session in the navigation path. Two routes are the same when they have the same session.
    struct SessionRoute: Hashable {
        let session: EditorSession
        static func == (a: Self, b: Self) -> Bool { a.session === b.session }
        func hash(into hasher: inout Hasher) { hasher.combine(ObjectIdentifier(session)) }
    }

    @State private var find = FindModel()
    @State private var path: [Route] = []
    @State private var session: EditorSession?

    var body: some View {
        NavigationStack(path: $path) {
            List {
                if let error = find.errorMessage {
                    Section {
                        Label(error, systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.red)
                    }
                }
                if find.isSearching {
                    HStack {
                        ProgressView()
                        Text("Searching…").foregroundStyle(.secondary)
                    }
                } else if find.hasSearched && find.songs.isEmpty && find.errorMessage == nil {
                    ContentUnavailableView.search(text: find.searchedQuery ?? "")
                }
                ForEach(find.songs) { song in
                    Button {
                        open(song)
                    } label: {
                        SongRow(song: song)
                    }
                    .tint(.primary)
                }
            }
            .overlay {
                if !find.hasSearched && !find.isSearching && find.errorMessage == nil {
                    ContentUnavailableView("Find a Song", systemImage: "music.note",
                                           description: Text("Search for a song or an artist, or paste a YouTube link."))
                }
            }
            .navigationTitle("New Clip")
            .searchable(text: $find.query, placement: .navigationBarDrawer(displayMode: .always),
                        prompt: "Song, artist or YouTube link")
            .onSubmit(of: .search) { find.submit() }
            .navigationDestination(for: Route.self) { route in
                switch route {
                case .sources:
                    SourcesScreen(find: find) { song, source in choose(song: song, source: source) }
                case .editor(let route):
                    EditorScreen(session: route.session, queue: queue, onMade: onMade)
                case .look(let route):
                    LookScreen(session: route.session)
                }
            }
        }
        #if DEBUG
        .task { await PhoneAutoTest.run(find: find, choose: choose, path: $path, session: { session }, queue: queue) }
        #endif
    }

    private func open(_ song: SearchSong) {
        find.selectedSongID = song.id
        if song.fromLink, let source = find.sources.first {
            choose(song: song, source: source)
        } else {
            path.append(.sources)
        }
    }

    /// Saves the song and source in the library, then opens the clip editor.
    private func choose(song: SearchSong, source: SourceResult) {
        do {
            let target = try EditorSession.saveChoice(song: song, source: source, database: database)
            session?.clip.stop()
            let style = session?.look.style
            let next = EditorSession(target: target, database: database)
            if let style { next.look.style = style }
            session = next
            path = [.sources, .editor(SessionRoute(session: next))].filter { $0 != .sources || path.contains(.sources) }
        } catch {
            find.errorMessage = "The library could not save the song: \(error.localizedDescription)"
        }
    }
}

/// A song from the search: the cover, the title, and the artist, album and year.
private struct SongRow: View {
    var song: SearchSong

    var body: some View {
        HStack(spacing: 12) {
            AsyncImage(url: song.artworkURL) { image in
                image.resizable().scaledToFill()
            } placeholder: {
                Image(systemName: song.fromLink ? "link" : "music.note")
                    .foregroundStyle(.secondary)
            }
            .frame(width: 48, height: 48)
            .background(.quaternary)
            .clipShape(RoundedRectangle(cornerRadius: 6))
            VStack(alignment: .leading, spacing: 2) {
                Text(song.song).font(.body.weight(.medium)).lineLimit(2)
                Text(song.details).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer(minLength: 0)
            if let seconds = song.seconds {
                Text(formatTime(seconds)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
        }
    }
}

/// The YouTube sources of the chosen song, best first.
struct SourcesScreen: View {
    let find: FindModel
    var onChoose: (SearchSong, SourceResult) -> Void

    var body: some View {
        List {
            if let song = find.selectedSong {
                Section {
                    Text("Choose the audio for “\(song.song)”. The best match is first.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                if find.isLoadingSources {
                    HStack {
                        ProgressView()
                        Text("Finding the audio on YouTube…").foregroundStyle(.secondary)
                    }
                }
                ForEach(find.sources) { source in
                    Button {
                        onChoose(song, source)
                    } label: {
                        SourceRow(source: source)
                    }
                    .tint(.primary)
                }
            }
        }
        .navigationTitle("Audio")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: find.selectedSongID) { await find.loadSources() }
    }
}

private struct SourceRow: View {
    var source: SourceResult

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(source.displayTitle).font(.body).lineLimit(2)
                Spacer(minLength: 8)
                Text(formatTime(source.duration)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
            HStack(spacing: 6) {
                if source.best {
                    BadgeText(label: "Best match", kind: .good)
                }
                ForEach(source.badges, id: \.label) { badge in
                    BadgeText(label: badge.label, kind: badge.kind)
                }
                if let channel = source.channel {
                    Text(channel).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
        }
        .padding(.vertical, 2)
    }
}

private struct BadgeText: View {
    var label: String
    var kind: SourceResult.Badge.Kind

    var body: some View {
        Text(label)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .foregroundStyle(color)
            .background(color.opacity(0.15), in: Capsule())
    }

    private var color: Color {
        switch kind {
        case .good: .green
        case .warn: .orange
        case .plain: .secondary
        }
    }
}
