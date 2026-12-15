import AVKit
import SwiftUI

/// The test screen of phases 1 and 2 (#203, #205). It uses the shared engine of the Mac app:
/// the song search (iTunes), the ranked YouTube sources, the link lookup and the audio cache.
/// Phase 3 replaces it with the real screens.
struct YTDLPTestView: View {
    @State private var versions = "Starting Python…"
    @State private var query = ""
    @State private var link = ""
    @State private var songs: [SearchSong] = []
    @State private var song: SearchSong?
    @State private var sources: [SourceResult] = []
    @State private var busy: String?
    @State private var progress: Double?
    @State private var player: AVPlayer?
    @State private var playing: String?
    @State private var error: String?
    @State private var task: Task<Void, Never>?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    LabeledContent("Engine", value: versions)
                }
                Section("Find a song") {
                    TextField("Artist and song", text: $query)
                        .submitLabel(.search)
                        .onSubmit { start("Searching") { try await searchSongs() } }
                    TextField("Or paste a YouTube link", text: $link)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .submitLabel(.go)
                        .onSubmit { start("Looking up") { try await lookUp() } }
                }
                if let busy {
                    Section {
                        HStack {
                            if let progress {
                                ProgressView(value: progress)
                            } else {
                                ProgressView()
                            }
                            Text(busy)
                            Spacer()
                            Button("Stop") { task?.cancel() }
                        }
                    }
                }
                if let error {
                    Section("Error") {
                        Text(error).foregroundStyle(.red).font(.callout)
                    }
                }
                if let player, let playing {
                    Section("Downloaded audio") {
                        Text(playing).font(.headline)
                        VideoPlayer(player: player).frame(height: 60)
                    }
                }
                if let song, !sources.isEmpty {
                    Section("Audio sources for “\(song.song)”: tap to download") {
                        ForEach(sources) { source in
                            Button {
                                start("Downloading") { try await download(source) }
                            } label: {
                                VStack(alignment: .leading) {
                                    Text(source.displayTitle).foregroundStyle(.primary)
                                    Text(([source.channel ?? "", formatTime(source.duration)] + source.badges.map(\.label))
                                        .filter { !$0.isEmpty }.joined(separator: " · "))
                                        .font(.caption).foregroundStyle(source.best ? .green : .secondary)
                                }
                            }
                            .disabled(busy != nil)
                        }
                    }
                }
                if !songs.isEmpty {
                    Section("Songs: tap to find the audio") {
                        ForEach(songs) { item in
                            Button {
                                start("Finding the audio") { try await findSources(item) }
                            } label: {
                                VStack(alignment: .leading) {
                                    Text(item.song).foregroundStyle(.primary)
                                    Text(item.details).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            .disabled(busy != nil)
                        }
                    }
                }
            }
            .navigationTitle("Song Clips")
            .task {
                do {
                    versions = try await PhoneYTDLP.versions()
                } catch {
                    versions = "Python did not start"
                    self.error = error.localizedDescription
                }
                #if DEBUG
                await autoTest()
                #endif
            }
        }
    }

    private func start(_ label: String, _ work: @escaping @MainActor () async throws -> Void) {
        guard busy == nil else { return }
        busy = label
        progress = nil
        error = nil
        task = Task {
            do {
                try await work()
            } catch is CancellationError {
                self.error = "Stopped."
            } catch {
                self.error = error.localizedDescription
            }
            busy = nil
            progress = nil
        }
    }

    private func searchSongs() async throws {
        let text = query.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return }
        songs = try await EngineAPI.searchSongs(text)
        song = nil
        sources = []
    }

    private func findSources(_ item: SearchSong) async throws {
        song = item
        sources = try await EngineAPI.sources(for: item)
    }

    private func lookUp() async throws {
        let text = link.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return }
        let (item, source) = try await EngineAPI.lookUp(link: text).asSongAndSource
        songs = []
        song = item
        sources = [source]
    }

    private func download(_ source: SourceResult) async throws {
        guard let id = source.youtubeId else { throw EngineError(message: "The source has no video ID.") }
        let file = try await AudioCache.audioFile(videoID: id, url: source.url) { value in
            Task { @MainActor in progress = value }
        }
        let size = (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        playing = "\(source.displayTitle) (\(ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file)))"
        player = AVPlayer(url: file)
    }

    #if DEBUG
    /// `-SCAutoSearch "artist song"` finds the song, finds its sources, then downloads the audio
    /// of the best source, and prints each step. It lets a script test the engine in the
    /// Simulator with no taps.
    private func autoTest() async {
        guard let text = UserDefaults.standard.string(forKey: "SCAutoSearch"), !text.isEmpty else { return }
        query = text
        do {
            try await searchSongs()
            print("AUTOTEST songs: \(songs.count); first: \(songs.first.map { "\($0.song) · \($0.details)" } ?? "none")")
            guard let first = songs.first else { return }
            try await findSources(first)
            print("AUTOTEST sources: \(sources.count); best: \(sources.first(where: \.best)?.displayTitle ?? "none")")
            guard let best = sources.first(where: \.best) ?? sources.first else { return }
            try await download(best)
            print("AUTOTEST download: \(playing ?? "none")")
            print("AUTOTEST file: \(AppInfo.fileURL(forLibraryPath: AudioCache.libraryPath(forVideo: best.youtubeId ?? "")).path)")
        } catch {
            print("AUTOTEST error: \(error.localizedDescription)")
        }
        print("AUTOTEST done")
    }
    #endif
}
