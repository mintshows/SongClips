import SwiftUI

/// The song and source saved in the library, passed to the Clip screen.
struct ClipTarget: Hashable {
    var songId: Int64
    var sourceId: Int64
    var title: String
    var artist: String
}

/// The screens after Find.
enum NewClipRoute: Hashable {
    case clip(ClipTarget)
    case make(ClipDraft)
    /// The Share screen for a made clip (its library ID).
    case share(Int64)
}

/// The New clip steps: Find, Clip, Make, then Share. Style (M3) comes later.
struct NewClipFlow: View {
    @Bindable var model: FindModel
    @Binding var path: [NewClipRoute]
    @Environment(\.appDatabase) private var database
    @Environment(\.postingCenter) private var posting

    var body: some View {
        NavigationStack(path: $path) {
            FindView(model: model) { song, source in
                next(song: song, source: source)
            }
            .navigationDestination(for: NewClipRoute.self) { route in
                switch route {
                case .clip(let target):
                    if let database {
                        ClipView(target: target, database: database) { draft in
                            path.append(.make(draft))
                        }
                    }
                case .make(let draft):
                    if let database {
                        MakeView(draft: draft, database: database) {
                            path.removeAll()
                        } onShare: { clipId in
                            path.append(.share(clipId))
                        }
                    }
                case .share(let clipId):
                    if let database {
                        ShareView(clipId: clipId, database: database, posting: posting)
                    }
                }
            }
        }
        #if DEBUG
        .task {
            // Test hooks: -SCInitialSearch "text" runs a search at launch.
            if model.query.isEmpty, let text = UserDefaults.standard.string(forKey: "SCInitialSearch") {
                model.query = text
                model.submit()
                // -SCAutoNext YES also presses Next when the best source is selected.
                guard UserDefaults.standard.bool(forKey: "SCAutoNext") else { return }
                while !Task.isCancelled {
                    if let song = model.selectedSong, let source = model.selectedSource, !model.isLoadingSources {
                        next(song: song, source: source)
                        return
                    }
                    try? await Task.sleep(for: .milliseconds(250))
                }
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
            path.append(.clip(ClipTarget(songId: savedSong.id!, sourceId: savedSource.id!,
                                         title: song.song, artist: song.artist)))
        } catch {
            model.errorMessage = "The library could not save the song: \(error.localizedDescription)"
        }
    }
}
