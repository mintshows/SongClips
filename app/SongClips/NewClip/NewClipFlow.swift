import SwiftUI

/// The song and source saved in the library, passed to the Clip screen.
struct ClipTarget: Hashable {
    var songId: Int64
    var sourceId: Int64
    var title: String
    var artist: String
}

/// The New clip steps: Find, then Clip (issue #5), Style (M3) and Share (M2).
struct NewClipFlow: View {
    @Bindable var model: FindModel
    @Binding var path: [ClipTarget]
    @Environment(\.appDatabase) private var database

    var body: some View {
        NavigationStack(path: $path) {
            FindView(model: model) { song, source in
                next(song: song, source: source)
            }
            .navigationDestination(for: ClipTarget.self) { target in
                ContentUnavailableView("Choose the clip", systemImage: "waveform",
                                       description: Text("\(target.title) by \(target.artist). The Clip screen comes in issue #5."))
            }
        }
        #if DEBUG
        .task {
            // Test hook: open the app with -SCInitialSearch "text" to run a search at launch.
            if model.query.isEmpty, let text = UserDefaults.standard.string(forKey: "SCInitialSearch") {
                model.query = text
                model.submit()
            }
        }
        #endif
    }

    /// Saves the song and source in the library, then opens the Clip screen.
    private func next(song: SearchSong, source: SourceResult) {
        guard let database else { return }
        do {
            let savedSong = try database.saveSong(Song(
                artist: song.artist, title: song.song, album: song.album, year: song.year,
                durationSeconds: song.seconds, artworkURL: song.artwork, itunesTrackId: song.trackId))
            let savedSource = try database.saveSource(Source(
                songId: savedSong.id!, youtubeId: source.youtubeId ?? source.url, url: source.url,
                title: source.displayTitle, channel: source.channel, durationSeconds: source.duration,
                isLive: source.isLive))
            path.append(ClipTarget(songId: savedSong.id!, sourceId: savedSource.id!,
                                   title: song.song, artist: song.artist))
        } catch {
            model.errorMessage = "The library could not save the song: \(error.localizedDescription)"
        }
    }
}
