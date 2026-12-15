import AVKit
import SwiftUI

/// The test screen of phase 1 (#203). It proves the 3 yt-dlp jobs of the app on the iPhone:
/// search YouTube, look up a link, and download the audio. Phase 3 replaces it with the real screens.
struct YTDLPTestView: View {
    struct Video: Identifiable, Hashable {
        var id: String
        var url: String
        var title: String
        var channel: String
        var seconds: Double?
    }

    @State private var versions = "Starting Python…"
    @State private var query = ""
    @State private var link = ""
    @State private var videos: [Video] = []
    @State private var busy: String?
    @State private var progress: Double?
    @State private var player: AVPlayer?
    @State private var playing: String?
    @State private var log: [String] = []
    @State private var error: String?
    @State private var task: Task<Void, Never>?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    LabeledContent("Engine", value: versions)
                }
                Section("Search YouTube") {
                    TextField("Artist and song", text: $query)
                        .submitLabel(.search)
                        .onSubmit { start("Searching") { try await search() } }
                        .accessibilityIdentifier("search")
                    TextField("Or paste a YouTube link", text: $link)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .submitLabel(.go)
                        .onSubmit { start("Looking up") { try await lookUp() } }
                        .accessibilityIdentifier("link")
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
                if !videos.isEmpty {
                    Section("Results: tap to download the audio") {
                        ForEach(videos) { video in
                            Button {
                                start("Downloading") { try await download(video) }
                            } label: {
                                VStack(alignment: .leading) {
                                    Text(video.title).foregroundStyle(.primary)
                                    Text([video.channel, duration(video.seconds)].filter { !$0.isEmpty }
                                        .joined(separator: " · "))
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            .disabled(busy != nil)
                        }
                    }
                }
                if !log.isEmpty {
                    Section("yt-dlp log") {
                        Text(log.joined(separator: "\n"))
                            .font(.caption2.monospaced())
                            .textSelection(.enabled)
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

    private func search() async throws {
        let text = query.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return }
        // The same arguments as SongSearch on the Mac.
        let result = try await PhoneYTDLP.json(["--flat-playlist", "--no-warnings", "--", "ytsearch10:\(text)"])
        log = result.log
        let info = try JSONSerialization.jsonObject(with: result.json) as? [String: Any] ?? [:]
        videos = (info["entries"] as? [[String: Any]] ?? []).compactMap(Self.video)
    }

    private func lookUp() async throws {
        let text = link.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return }
        let result = try await PhoneYTDLP.json(["--no-warnings", "--no-playlist", "--", text])
        log = result.log
        let info = try JSONSerialization.jsonObject(with: result.json) as? [String: Any] ?? [:]
        videos = Self.video(info).map { [$0] } ?? []
    }

    private func download(_ video: Video) async throws {
        let folder = URL.cachesDirectory.appending(path: "audio/\(video.id)")
        try? FileManager.default.removeItem(at: folder)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // The same arguments as AudioCache on the Mac.
        log = try await PhoneYTDLP.download(
            ["-f", "bestaudio[ext=m4a]", "--no-playlist", "--newline", "--no-warnings",
             "-o", folder.appending(path: "audio.%(ext)s").path, "--", video.url]
        ) { value in
            Task { @MainActor in progress = value }
        }
        let file = folder.appending(path: "audio.m4a")
        guard FileManager.default.fileExists(atPath: file.path) else {
            throw PythonRuntime.PythonError(message: "yt-dlp finished, but there is no audio.m4a")
        }
        let size = (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        playing = "\(video.title) (\(ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file)))"
        player = AVPlayer(url: file)
    }

    #if DEBUG
    /// `-SCAutoSearch "artist song"` searches, then downloads the audio of the first result, and
    /// prints each step. It lets a script test yt-dlp in the Simulator with no taps.
    private func autoTest() async {
        guard let text = UserDefaults.standard.string(forKey: "SCAutoSearch"), !text.isEmpty else { return }
        query = text
        do {
            try await search()
            print("AUTOTEST search: \(videos.count) results; first: \(videos.first?.title ?? "none")")
            guard let first = videos.first else { return }
            try await download(first)
            print("AUTOTEST download: \(playing ?? "none")")
        } catch {
            print("AUTOTEST error: \(error.localizedDescription)")
        }
        print("AUTOTEST log:\n" + log.joined(separator: "\n"))
    }
    #endif

    private static func video(_ entry: [String: Any]) -> Video? {
        guard let id = entry["id"] as? String else { return nil }
        let url = entry["webpage_url"] as? String ?? entry["url"] as? String ?? "https://www.youtube.com/watch?v=\(id)"
        return Video(id: id, url: url, title: entry["title"] as? String ?? id,
                     channel: entry["channel"] as? String ?? entry["uploader"] as? String ?? "",
                     seconds: (entry["duration"] as? NSNumber)?.doubleValue)
    }

    private func duration(_ seconds: Double?) -> String {
        guard let seconds, seconds.isFinite else { return "" }
        let s = Int(seconds.rounded())
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}
