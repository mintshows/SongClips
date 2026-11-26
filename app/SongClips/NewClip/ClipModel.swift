import AVFoundation
import Foundation
import Observation

/// The values the Make step (issue #6) needs to render the clip.
struct ClipDraft: Hashable {
    var songId: Int64
    var sourceId: Int64
    var title: String
    var artist: String
    var startSeconds: Double
    var lengthSeconds: Double
    var fadeIn: Double
    var fadeOut: Double
}

extension ClipDraft {
    /// The same part of the same song as a clip in the library, to make it again (issue #23).
    /// Nil when the clip has no source video, as some clips from the old scripts.
    init?(remaking summary: ClipSummary) {
        guard let songId = summary.song.id, let sourceId = summary.clip.sourceId else { return nil }
        let clip = summary.clip
        self.init(songId: songId, sourceId: sourceId, title: summary.song.title, artist: summary.song.artist,
                  startSeconds: clip.startSeconds, lengthSeconds: clip.lengthSeconds,
                  fadeIn: clip.fadeIn, fadeOut: clip.fadeOut)
    }
}

/// State of the Clip screen: the cached song audio, the waveform, the clip window and playback.
@Observable @MainActor
final class ClipModel {
    enum Phase: Equatable {
        case loading(String)
        case downloading(Double?)
        case ready
        case failed(String)
    }

    static let lengths: [Double] = [15, 30, 60]
    /// One click of the lyrics timing control.
    static let lyricsStep = 0.5
    static let fadeInSeconds = 0.5
    static let fadeOutSeconds = 1.5

    let target: ClipTarget
    private let database: AppDatabase

    private(set) var phase: Phase = .loading("Loading…")
    private(set) var song: Song?
    private(set) var source: Source?
    private(set) var waveform: Waveform = .empty
    private(set) var start: Double = 0
    private(set) var length: Double = 30
    var fadeIn = true
    var fadeOut = true
    /// The seconds to add to the lyric times for this source (issue #25).
    private(set) var lyricsOffset: Double = 0
    /// Set when the library could not save the lyrics timing.
    private(set) var lyricsOffsetError: String?
    private(set) var isPlaying = false
    private(set) var playhead: Double = 0

    private var player: AVAudioPlayer?
    private var playTask: Task<Void, Never>?

    init(target: ClipTarget, database: AppDatabase) {
        self.target = target
        self.database = database
    }

    var duration: Double { waveform.duration }
    var end: Double { min(duration, start + length) }

    var draft: ClipDraft {
        ClipDraft(songId: target.songId, sourceId: target.sourceId, title: target.title, artist: target.artist,
                  startSeconds: start, lengthSeconds: end - start,
                  fadeIn: fadeIn ? Self.fadeInSeconds : 0, fadeOut: fadeOut ? Self.fadeOutSeconds : 0)
    }

    // MARK: Loading

    /// Gets the audio (from the cache or YouTube), reads the waveform and suggests a start.
    func prepare() async {
        if phase == .ready { return }
        do {
            guard let source = try database.source(id: target.sourceId),
                  let song = try database.song(id: target.songId) else {
                phase = .failed("The song is no longer in the library.")
                return
            }
            self.song = song
            self.source = source
            lyricsOffset = source.lyricsOffset

            let file: URL
            if let path = source.audioPath, FileManager.default.fileExists(atPath: AppInfo.fileURL(forLibraryPath: path).path) {
                file = AppInfo.fileURL(forLibraryPath: path)
            } else {
                phase = .downloading(nil)
                file = try await AudioCache.audioFile(videoID: source.youtubeId, url: source.url) { [weak self] value in
                    Task { @MainActor in
                        if case .downloading = self?.phase { self?.phase = .downloading(value) }
                    }
                }
                var updated = source
                updated.audioPath = AudioCache.libraryPath(forVideo: source.youtubeId)
                self.source = try database.saveSource(updated)
            }

            phase = .loading("Reading the audio…")
            waveform = try await Waveform.load(from: file)
            let player = try AVAudioPlayer(contentsOf: file)
            player.prepareToPlay()
            self.player = player

            length = min(30, duration)
            start = waveform.loudestStart(length: length)
            playhead = start
            phase = .ready
        } catch is CancellationError {
            phase = .loading("Loading…")
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }

    func retry() async {
        phase = .loading("Loading…")
        await prepare()
    }

    // MARK: Clip window

    func setStart(_ seconds: Double) {
        let latest = max(0, duration - length)
        start = (min(max(0, seconds), latest) * 10).rounded() / 10
        if isPlaying { play() } else { playhead = start }
    }

    func nudge(by seconds: Double) { setStart(start + seconds) }

    func setLength(_ seconds: Double) {
        length = min(seconds, duration)
        setStart(start)
    }

    func useLoudestPart() { setStart(waveform.loudestStart(length: length)) }

    /// Starts the clip at a lyric line. With a fade in, the clip starts a little earlier, so the
    /// fade is done when the line starts.
    func startAtLyric(_ seconds: Double) {
        setStart(seconds - (fadeIn ? Self.fadeInSeconds : 0))
    }

    // MARK: Lyrics timing

    /// Moves the lyrics later (more than 0) or earlier (less than 0), and keeps the timing for this source.
    func nudgeLyrics(by seconds: Double) { setLyricsOffset(lyricsOffset + seconds) }

    func setLyricsOffset(_ seconds: Double) {
        let value = (seconds * 10).rounded() / 10
        lyricsOffset = value
        do {
            try database.setLyricsOffset(sourceId: target.sourceId, seconds: value)
            lyricsOffsetError = nil
        } catch {
            lyricsOffsetError = "The library could not save the lyrics timing: \(error.localizedDescription)"
        }
    }

    // MARK: Playback

    func togglePlay() { isPlaying ? stop() : play() }

    func play() {
        guard let player else { return }
        playTask?.cancel()
        player.currentTime = start
        player.volume = fadeIn ? 0 : 1
        player.play()
        if fadeIn { player.setVolume(1, fadeDuration: Self.fadeInSeconds) }
        isPlaying = true

        let end = self.end
        let fadeOut = self.fadeOut
        playTask = Task { [weak self] in
            var fading = false
            while !Task.isCancelled {
                guard let self, let player = self.player else { return }
                self.playhead = player.currentTime
                if fadeOut, !fading, self.playhead >= end - Self.fadeOutSeconds {
                    fading = true
                    player.setVolume(0, fadeDuration: max(0.05, end - self.playhead))
                }
                if self.playhead >= end || !player.isPlaying {
                    self.stop()
                    return
                }
                try? await Task.sleep(for: .milliseconds(30))
            }
        }
    }

    func stop() {
        playTask?.cancel()
        playTask = nil
        player?.pause()
        isPlaying = false
        playhead = start
    }
}
