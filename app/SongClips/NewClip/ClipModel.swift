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
final class ClipModel: UndoRegistering {
    enum Phase: Equatable {
        case loading(String)
        case downloading(Double?)
        /// The user stopped the download. Download Again starts it again.
        case stopped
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
    private(set) var fadeIn = true
    private(set) var fadeOut = true
    /// The seconds to add to the lyric times for this source (issue #25).
    private(set) var lyricsOffset: Double = 0
    /// Set when the library could not save the lyrics timing.
    private(set) var lyricsOffsetError: String?
    private(set) var isPlaying = false
    private(set) var playhead: Double = 0

    private var player: AVAudioPlayer?
    private var playTask: Task<Void, Never>?

    @ObservationIgnored weak var undoManager: UndoManager?
    /// The clip window when a drag began. One drag is one undo action.
    @ObservationIgnored private var dragOrigin: ClipWindow?
    /// The lyrics timing when a drag of the lyric lane began (issue #70). One drag is one undo action.
    @ObservationIgnored private var lyricsDragOrigin: Double?

    /// Gets the audio file of a video: the YouTube ID, the URL and a progress callback.
    typealias Download = @Sendable (String, String, (@Sendable (Double) -> Void)?) async throws -> URL
    private let download: Download
    /// The download that runs now, so that Cancel Download can stop it.
    @ObservationIgnored private var downloadTask: Task<URL, Error>?

    /// `download` is for tests. The app gets the audio with yt-dlp.
    init(target: ClipTarget, database: AppDatabase,
         download: @escaping Download = { try await AudioCache.audioFile(videoID: $0, url: $1, onProgress: $2) }) {
        self.target = target
        self.database = database
        self.download = download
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
                let download = self.download
                let (id, url) = (source.youtubeId, source.url)
                let task = Task<URL, Error> {
                    try await download(id, url) { [weak self] value in
                        Task { @MainActor in
                            if case .downloading = self?.phase { self?.phase = .downloading(value) }
                        }
                    }
                }
                downloadTask = task
                defer { downloadTask = nil }
                do {
                    // The download stops when the window closes too.
                    file = try await withTaskCancellationHandler { try await task.value } onCancel: { task.cancel() }
                } catch {
                    // Cancel Download, not a closed window.
                    if task.isCancelled && !Task.isCancelled {
                        phase = .stopped
                        return
                    }
                    throw error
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

    #if DEBUG
    /// For tests: the clip screen is ready with this waveform and no audio player.
    func prepareForTests(waveform: Waveform) {
        self.waveform = waveform
        length = min(30, duration)
        start = 0
        phase = .ready
    }
    #endif

    /// Stops the audio download. The preview and the look stay as they are.
    func cancelDownload() {
        guard case .downloading = phase else { return }
        downloadTask?.cancel()
    }

    func retry() async {
        phase = .loading("Loading…")
        await prepare()
    }

    // MARK: Clip window

    /// The values that Undo puts back.
    struct ClipWindow: Equatable {
        var start: Double
        var length: Double
        var fadeIn: Bool
        var fadeOut: Bool
    }

    var window: ClipWindow { ClipWindow(start: start, length: length, fadeIn: fadeIn, fadeOut: fadeOut) }

    func setStart(_ seconds: Double) {
        change("Move Clip") { place(seconds) }
    }

    func nudge(by seconds: Double) { setStart(start + seconds) }

    func setLength(_ seconds: Double) {
        change("Change Length") {
            length = min(seconds, duration)
            place(start)
        }
    }

    func useLoudestPart() {
        change("Move to Loudest Part") { place(waveform.loudestStart(length: length)) }
    }

    /// Starts the clip at a lyric line. With a fade in, the clip starts a little earlier, so the
    /// fade is done when the line starts.
    func startAtLyric(_ seconds: Double) {
        change("Start at Lyric Line") { place(seconds - (fadeIn ? Self.fadeInSeconds : 0)) }
    }

    func setFadeIn(_ on: Bool) {
        change("Fade In") { fadeIn = on }
    }

    func setFadeOut(_ on: Bool) {
        change("Fade Out") { fadeOut = on }
    }

    /// Moves the clip while the pointer drags the clip window.
    func drag(to seconds: Double) {
        if dragOrigin == nil { dragOrigin = window }
        place(seconds)
    }

    /// Ends the drag. The undo puts the clip back where it was when the drag began.
    func endDrag() {
        if let dragOrigin { registerUndo("Move Clip", from: dragOrigin) }
        dragOrigin = nil
    }

    /// Puts the start in the song, on a tenth of a second.
    private func place(_ seconds: Double) {
        let latest = max(0, duration - length)
        start = (min(max(0, seconds), latest) * 10).rounded() / 10
        if isPlaying { play() } else { playhead = start }
    }

    private func change(_ name: String, _ body: () -> Void) {
        let before = window
        body()
        registerUndo(name, from: before)
    }

    private func registerUndo(_ name: String, from old: ClipWindow) {
        undoManager?.registerChange(name, on: self, from: old, to: window) { $0.apply($1) }
    }

    private func apply(_ window: ClipWindow) {
        length = window.length
        fadeIn = window.fadeIn
        fadeOut = window.fadeOut
        place(window.start)
    }

    // MARK: Lyrics timing

    /// Moves the lyrics later (more than 0) or earlier (less than 0), and keeps the timing for this source.
    func nudgeLyrics(by seconds: Double) { setLyricsOffset(lyricsOffset + seconds) }

    func setLyricsOffset(_ seconds: Double) {
        let old = lyricsOffset
        saveLyricsOffset(seconds)
        undoManager?.registerChange("Change Lyrics Timing", on: self, from: old, to: lyricsOffset) {
            $0.saveLyricsOffset($1)
        }
    }

    /// The lyrics timing goes from 60 s earlier to 60 s later.
    static let lyricsOffsetRange: ClosedRange<Double> = -60...60

    /// Moves all lyric lines while the pointer drags the lyric lane. The library keeps the
    /// timing when the drag ends.
    func dragLyrics(to seconds: Double) {
        if lyricsDragOrigin == nil { lyricsDragOrigin = lyricsOffset }
        lyricsOffset = (min(max(seconds, Self.lyricsOffsetRange.lowerBound), Self.lyricsOffsetRange.upperBound) * 10).rounded() / 10
    }

    /// Ends the drag of the lyric lane. The undo puts the lyrics back where they were when the drag began.
    func endLyricsDrag() {
        guard let origin = lyricsDragOrigin else { return }
        lyricsDragOrigin = nil
        saveLyricsOffset(lyricsOffset)
        undoManager?.registerChange("Change Lyrics Timing", on: self, from: origin, to: lyricsOffset) {
            $0.saveLyricsOffset($1)
        }
    }

    private func saveLyricsOffset(_ seconds: Double) {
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
