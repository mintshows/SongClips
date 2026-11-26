import AVFoundation
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import SongClips

/// Audio tools that write a short tone in place of yt-dlp and ffmpeg. No test downloads audio.
final class FakeAudioTools: AudioTools, @unchecked Sendable {
    struct Cut: Equatable {
        var file: String
        var start: Double
        var length: Double
        var fadeIn: Double = 0
        var fadeOut: Double = 0
    }

    private let lock = NSLock()
    private var cutLog: [Cut] = []
    private var downloadLog: [ClosedRange<Double>?] = []
    /// The section download fails.
    var sectionFails = false
    /// The length of a clip that is cut from the section, when the section is too short.
    var sectionSeconds: Double?

    var cuts: [Cut] { lock.withLock { cutLog } }
    var downloads: [ClosedRange<Double>?] { lock.withLock { downloadLog } }

    func cut(_ file: URL, start: Double, length: Double, fadeIn: Double, fadeOut: Double, to output: URL) async throws {
        lock.withLock { cutLog.append(Cut(file: file.lastPathComponent, start: start, length: length, fadeIn: fadeIn, fadeOut: fadeOut)) }
        let seconds = file.lastPathComponent.hasPrefix("section.") ? (sectionSeconds ?? length) : length
        try ClipFilesTests.writeTone(seconds: seconds, to: output)
    }

    func download(_ url: String, section: ClosedRange<Double>?, into folder: URL, name: String) async throws -> URL {
        lock.withLock { downloadLog.append(section) }
        if section != nil && sectionFails { throw EngineError(message: "HTTP Error 403") }
        let file = folder.appending(path: "\(name).webm")
        try Data("audio".utf8).write(to: file)
        return file
    }
}

@Suite("Clip files")
struct ClipFilesTests {
    static let artworkPath = "/image/thumb/Music/x/1400x1400bb.jpg"
    static let lookup = #"""
    {"results": [{"wrapperType": "track", "trackId": 7, "artistName": "Radiohead", "trackName": "Weird Fishes/Arpeggi",
      "collectionName": "In Rainbows", "trackTimeMillis": 318187,
      "artworkUrl100": "https://is1.mzstatic.com/image/thumb/Music/x/100x100bb.jpg"}]}
    """#

    /// An AAC file with a quiet tone.
    static func writeTone(seconds: Double, to url: URL) throws {
        let rate = 44_100.0
        let file = try AVAudioFile(forWriting: url, settings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: rate, AVNumberOfChannelsKey: 2,
        ])
        let frames = AVAudioFrameCount(seconds * rate)
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: frames))
        buffer.frameLength = frames
        for channel in 0..<Int(file.processingFormat.channelCount) {
            let data = buffer.floatChannelData![channel]
            for i in 0..<Int(frames) { data[i] = 0.1 * Float(sin(2 * .pi * 440 * Double(i) / rate)) }
        }
        try file.write(from: buffer)
    }

    /// A PNG of one color.
    static func png(width: Int, height: Int) throws -> Data {
        let context = try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                             space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(red: 0.2, green: 0.4, blue: 0.8, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let data = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, try #require(context.makeImage()), nil)
        #expect(CGImageDestinationFinalize(destination))
        return data as Data
    }

    static func pixelSize(of url: URL) -> (Int, Int)? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        return (image.width, image.height)
    }

    /// The folders of one test: the clip folder and the work folder.
    struct Setup {
        let root = FileManager.default.temporaryDirectory.appending(path: "ClipFilesTests-\(UUID().uuidString)")
        var clips: URL { root.appending(path: "clips/ABC") }
        var work: URL { root.appending(path: "work") }

        init() throws {
            try FileManager.default.createDirectory(at: root.appending(path: "work"), withIntermediateDirectories: true)
        }

        func remove() { try? FileManager.default.removeItem(at: root) }
    }

    final class Steps: @unchecked Sendable {
        private let lock = NSLock()
        private var list: [MakeStep] = []
        var steps: [MakeStep] { lock.withLock { list } }
        func add(_ step: MakeStep?) { if let step { lock.withLock { list.append(step) } } }
    }

    static func request(song: Song = Song(id: 1, artist: "Radiohead", title: "Weird Fishes/Arpeggi", album: "In Rainbows", itunesTrackId: 7),
                        source: Source = Source(id: 2, songId: 1, youtubeId: "v", url: "https://www.youtube.com/watch?v=v",
                                                title: "Radiohead - Weird Fishes", durationSeconds: 300),
                        start: Double = 102, length: Double = 30, fades: Bool = false,
                        audioFile: URL? = URL(filePath: "/cache/audio/v.m4a"), folder: URL) -> MakeClipRequest {
        MakeClipRequest(song: song, source: source, startSeconds: start, lengthSeconds: length,
                        fadeIn: fades ? 0.5 : 0, fadeOut: fades ? 1.5 : 0, style: ClipStyle(),
                        audioFile: audioFile, outputFolder: folder)
    }

    static func maker(_ setup: Setup, http: FakeHTTP, youtube: FakeYouTube = FakeYouTube(),
                      audio: FakeAudioTools) -> ClipFileMaker {
        ClipFileMaker(http: http, youtube: youtube, audio: audio, workFolder: setup.work)
    }

    static func itunesHTTP() throws -> FakeHTTP {
        let http = FakeHTTP(["/lookup": [(200, lookup)]])
        http.dataReplies[artworkPath] = try png(width: 2000, height: 1600)
        return http
    }

    @Test func theClipIsCutFromTheSavedSongWithTheITunesCover() async throws {
        let setup = try Setup()
        defer { setup.remove() }
        let audio = FakeAudioTools()
        let steps = Steps()

        let result = try await Self.maker(setup, http: try Self.itunesHTTP(), audio: audio)
            .make(Self.request(fades: true, folder: setup.clips)) { step, _ in steps.add(step) }

        let name = "Radiohead - Weird Fishes Arpeggi (1m42s)"
        #expect(result.output == setup.clips.appending(path: "\(name).mp4").path)
        #expect(result.audio == setup.clips.appending(path: "\(name).m4a").path)
        #expect(result.cover == setup.clips.appending(path: "\(name).jpg").path)
        #expect(result.artwork == "iTunes (In Rainbows)")
        #expect(abs((result.seconds ?? 0) - 30) < 0.1)
        #expect(FileManager.default.fileExists(atPath: result.audio!))
        #expect(!FileManager.default.fileExists(atPath: result.output), "The render writes the video later")
        #expect(Self.pixelSize(of: URL(filePath: result.cover!)) ?? (0, 0) == (1400, 1400))
        #expect(audio.cuts == [.init(file: "v.m4a", start: 102, length: 30, fadeIn: 0.5, fadeOut: 1.5)])
        #expect(audio.downloads.isEmpty)
        #expect(steps.steps == [.lookup, .download, .artwork])
        #expect(try FileManager.default.contentsOfDirectory(atPath: setup.work.path).isEmpty, "The work folder is deleted")
    }

    @Test func theClipStopsAtTheEndOfTheVideo() async throws {
        let setup = try Setup()
        defer { setup.remove() }
        let audio = FakeAudioTools()
        let source = Source(id: 2, songId: 1, youtubeId: "v", url: "https://www.youtube.com/watch?v=v",
                            title: "Weird Fishes (Live at KEXP)", durationSeconds: 110)

        let result = try await Self.maker(setup, http: try Self.itunesHTTP(), audio: audio)
            .make(Self.request(source: source, start: 100, length: 30, folder: setup.clips)) { _, _ in }

        #expect(URL(filePath: result.output).lastPathComponent == "Radiohead - Weird Fishes Arpeggi (1m40s, 10s, live).mp4")
        #expect(audio.cuts.map(\.length) == [10])
    }

    @Test func aStartAfterTheEndIsAnError() async throws {
        let setup = try Setup()
        defer { setup.remove() }
        let audio = FakeAudioTools()
        await #expect {
            try await Self.maker(setup, http: try Self.itunesHTTP(), audio: audio)
                .make(Self.request(start: 300, folder: setup.clips)) { _, _ in }
        } throws: { error in
            (error as? EngineError)?.message == "The start 5:00 is after the end of the video (5:00)."
        }
        #expect(audio.cuts.isEmpty)
    }

    @Test func aSourceWithNoLengthGetsItFromYouTube() async throws {
        let setup = try Setup()
        defer { setup.remove() }
        let source = Source(id: 2, songId: 1, youtubeId: "v", url: "https://www.youtube.com/watch?v=v", title: "Song")
        let youtube = FakeYouTube(videos: [source.url: VideoEntry(id: "v", title: "Song", duration: 120)])
        let audio = FakeAudioTools()

        _ = try await Self.maker(setup, http: try Self.itunesHTTP(), youtube: youtube, audio: audio)
            .make(Self.request(source: source, start: 100, length: 30, folder: setup.clips)) { _, _ in }

        #expect(audio.cuts.map(\.length) == [20])
    }

    @Test func withNoSavedSongOnlyThePartIsDownloaded() async throws {
        let setup = try Setup()
        defer { setup.remove() }
        let audio = FakeAudioTools()

        _ = try await Self.maker(setup, http: try Self.itunesHTTP(), audio: audio)
            .make(Self.request(audioFile: nil, folder: setup.clips)) { _, _ in }

        #expect(audio.downloads == [102...132])
        #expect(audio.cuts == [.init(file: "section.webm", start: 0, length: 30)])
    }

    @Test func aShortPartGivesAWholeDownload() async throws {
        let setup = try Setup()
        defer { setup.remove() }
        let audio = FakeAudioTools()
        audio.sectionSeconds = 20

        let result = try await Self.maker(setup, http: try Self.itunesHTTP(), audio: audio)
            .make(Self.request(audioFile: nil, folder: setup.clips)) { _, _ in }

        #expect(audio.downloads == [102...132, nil])
        #expect(audio.cuts.last == .init(file: "full.webm", start: 102, length: 30))
        #expect(abs((result.seconds ?? 0) - 30) < 0.1)
    }

    @Test func aFailedPartGivesAWholeDownload() async throws {
        let setup = try Setup()
        defer { setup.remove() }
        let audio = FakeAudioTools()
        audio.sectionFails = true

        _ = try await Self.maker(setup, http: try Self.itunesHTTP(), audio: audio)
            .make(Self.request(audioFile: nil, folder: setup.clips)) { _, _ in }

        #expect(audio.downloads == [102...132, nil])
        #expect(audio.cuts == [.init(file: "full.webm", start: 102, length: 30)])
    }

    @Test func aPastedVideoOfAnotherArtistGetsTheLargestYouTubeThumbnail() async throws {
        let setup = try Setup()
        defer { setup.remove() }
        let search = #"{"results": [{"wrapperType": "track", "artistName": "Someone Else", "trackName": "Song", "artworkUrl100": "https://is1.mzstatic.com/a/100x100bb.jpg"}]}"#
        let http = FakeHTTP(["/search": [(200, search)]])
        http.dataReplies["/a/1400x1400bb.jpg"] = try Self.png(width: 100, height: 100)
        http.dataReplies["/vi/v/maxresdefault.jpg"] = try Self.png(width: 1280, height: 720)
        let source = Source(id: 2, songId: 1, youtubeId: "v", url: "https://www.youtube.com/watch?v=v", title: "Song", durationSeconds: 200)
        let video = VideoEntry(id: "v", title: "Song", duration: 200, thumbnails: [
            .init(url: "https://i.ytimg.com/vi/v/default.jpg", width: 120, height: 90),
            .init(url: "https://i.ytimg.com/vi/v/broken.jpg", width: 1920, height: 1080),
            .init(url: "https://i.ytimg.com/vi/v/maxresdefault.jpg", width: 1280, height: 720),
        ])

        let result = try await Self.maker(setup, http: http, youtube: FakeYouTube(videos: [source.url: video]), audio: FakeAudioTools())
            .make(Self.request(song: Song(id: 1, artist: "Band", title: "Song"), source: source, folder: setup.clips)) { _, _ in }

        #expect(result.artwork == "YouTube thumbnail")
        #expect(Self.pixelSize(of: URL(filePath: result.cover!)) ?? (0, 0) == (720, 720))
        #expect(http.requests(to: "/a/1400x1400bb.jpg").isEmpty, "The cover of another artist is not used")
        #expect(http.requests(to: "/vi/v/broken.jpg").count == 1, "The largest thumbnail is tried first")
        #expect(http.requests(to: "/vi/v/default.jpg").isEmpty)
    }

    @Test func noArtworkIsAnError() async throws {
        let setup = try Setup()
        defer { setup.remove() }
        let source = Source(id: 2, songId: 1, youtubeId: "v", url: "https://www.youtube.com/watch?v=v", title: "Song", durationSeconds: 200)
        await #expect {
            try await Self.maker(setup, http: FakeHTTP([:]), audio: FakeAudioTools())
                .make(Self.request(song: Song(id: 1, artist: "Band", title: "Song"), source: source, folder: setup.clips)) { _, _ in }
        } throws: { error in
            (error as? EngineError)?.message == "No artwork was found for the clip."
        }
    }

    /// The expected names come from songclip.py (fmt_ts and safe_name).
    @Test(arguments: [
        ("Radiohead", "Weird Fishes/Arpeggi", 102.0, 30.0, false, "Radiohead - Weird Fishes Arpeggi (1m42s)"),
        ("AC/DC", #"Who: "Me"?"#, 0, 45, true, "AC DC - Who Me (0m00s, 45s, live)"),
        ("A", "B", 102.5, 30.5, false, "A - B (1m42s)"),
        ("A", "B", 103.5, 29.5, false, "A - B (1m44s)"),
        ("  x  ", "y|z", 3599.6, 20.25, false, "x - y z (60m00s, 20s)"),
    ])
    func fileNamesMatchPython(artist: String, title: String, start: Double, length: Double, live: Bool, expected: String) {
        #expect(ClipFileMaker.fileName(artist: artist, title: title, start: start, length: length, live: live) == expected)
    }

    @Test func theToolsGetTheClipValues() {
        let cut = CommandLineAudioTools.cutArguments(URL(filePath: "/a/full.webm"), start: 102, length: 30,
                                                      fadeIn: 0.5, fadeOut: 1.5, to: URL(filePath: "/a/clip.m4a"))
        #expect(cut == ["-y", "-v", "error", "-ss", "102.000", "-i", "/a/full.webm", "-t", "30.000", "-vn",
                        "-af", "afade=t=in:st=0:d=0.500,afade=t=out:st=28.500:d=1.500",
                        "-c:a", "aac", "-b:a", "256k", "-ar", "44100", "/a/clip.m4a"])
        let plain = CommandLineAudioTools.cutArguments(URL(filePath: "/a/x.m4a"), start: 0, length: 10,
                                                        fadeIn: 0, fadeOut: 0, to: URL(filePath: "/a/clip.m4a"))
        #expect(!plain.contains("-af"))

        let part = CommandLineAudioTools.downloadArguments("-link", section: 102...132, into: URL(filePath: "/w"), name: "section")
        #expect(part == ["-f", "bestaudio/best", "--no-playlist", "--no-warnings",
                         "--download-sections", "*102.000-132.000", "-o", "/w/section.%(ext)s", "--", "-link"])
        let whole = CommandLineAudioTools.downloadArguments("https://y/v", section: nil, into: URL(filePath: "/w"), name: "full")
        #expect(!whole.contains("--download-sections"))
    }
}
