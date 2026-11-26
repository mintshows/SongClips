import AVFoundation
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import SongClips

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

    /// The folders of one test: the clip folder and a song file with a tone.
    struct Setup {
        let root = FileManager.default.temporaryDirectory.appending(path: "ClipFilesTests-\(UUID().uuidString)")
        var clips: URL { root.appending(path: "clips/ABC") }
        var songFile: URL { root.appending(path: "song.m4a") }

        init(songSeconds: Double = 20) throws {
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            try ClipFilesTests.writeTone(seconds: songSeconds, to: songFile)
        }

        func remove() { try? FileManager.default.removeItem(at: root) }
    }

    /// Keeps the song downloads of a test.
    final class Downloads: @unchecked Sendable {
        private let lock = NSLock()
        private var list: [String] = []
        var videoIDs: [String] { lock.withLock { list } }
        func add(_ id: String) { lock.withLock { list.append(id) } }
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
                        start: Double = 5, length: Double = 10, fades: Bool = false,
                        audioFile: URL?, folder: URL) -> MakeClipRequest {
        MakeClipRequest(song: song, source: source, startSeconds: start, lengthSeconds: length,
                        fadeIn: fades ? 0.5 : 0, fadeOut: fades ? 1.5 : 0, style: ClipStyle(),
                        audioFile: audioFile, outputFolder: folder)
    }

    /// A file maker whose song download gives the tone of the setup.
    static func maker(_ setup: Setup, http: FakeHTTP, youtube: FakeYouTube = FakeYouTube(),
                      downloads: Downloads = Downloads()) -> ClipFileMaker {
        let song = setup.songFile
        return ClipFileMaker(http: http, youtube: youtube, songAudio: { videoID, _ in
            downloads.add(videoID)
            return song
        })
    }

    static func itunesHTTP() throws -> FakeHTTP {
        let http = FakeHTTP(["/lookup": [(200, lookup)]])
        http.dataReplies[artworkPath] = try png(width: 2000, height: 1600)
        return http
    }

    static func seconds(_ path: String?) async throws -> Double {
        try await ClipFileMaker.duration(of: URL(filePath: try #require(path)))
    }

    @Test func theClipIsCutFromTheSavedSongWithTheITunesCover() async throws {
        let setup = try Setup(songSeconds: 140)
        defer { setup.remove() }
        let downloads = Downloads()
        let steps = Steps()

        let result = try await Self.maker(setup, http: try Self.itunesHTTP(), downloads: downloads)
            .make(Self.request(start: 102, length: 30, fades: true, audioFile: setup.songFile, folder: setup.clips)) { step, _ in
                steps.add(step)
            }

        let name = "Radiohead - Weird Fishes Arpeggi (1m42s)"
        #expect(result.output == setup.clips.appending(path: "\(name).mp4").path)
        #expect(result.audio == setup.clips.appending(path: "\(name).m4a").path)
        #expect(result.cover == setup.clips.appending(path: "\(name).jpg").path)
        #expect(result.artwork == "iTunes (In Rainbows)")
        #expect(abs((result.seconds ?? 0) - 30) < 0.1)
        #expect(!FileManager.default.fileExists(atPath: result.output), "The render writes the video later")
        #expect(Self.pixelSize(of: URL(filePath: result.cover!)) ?? (0, 0) == (1400, 1400))
        #expect(downloads.videoIDs.isEmpty, "The saved song needs no download")
        #expect(steps.steps == [.lookup, .download, .artwork])
    }

    @Test func theClipStopsAtTheEndOfTheVideo() async throws {
        let setup = try Setup()
        defer { setup.remove() }
        let source = Source(id: 2, songId: 1, youtubeId: "v", url: "https://www.youtube.com/watch?v=v",
                            title: "Weird Fishes (Live at KEXP)", durationSeconds: 20)

        let result = try await Self.maker(setup, http: try Self.itunesHTTP())
            .make(Self.request(source: source, start: 14, length: 30, audioFile: setup.songFile, folder: setup.clips)) { _, _ in }

        #expect(URL(filePath: result.output).lastPathComponent == "Radiohead - Weird Fishes Arpeggi (0m14s, 6s, live).mp4")
        #expect(abs((result.seconds ?? 0) - 6) < 0.1)
    }

    @Test func aStartAfterTheEndIsAnError() async throws {
        let setup = try Setup()
        defer { setup.remove() }
        await #expect {
            try await Self.maker(setup, http: try Self.itunesHTTP())
                .make(Self.request(start: 300, audioFile: setup.songFile, folder: setup.clips)) { _, _ in }
        } throws: { error in
            (error as? EngineError)?.message == "The start 5:00 is after the end of the video (5:00)."
        }
    }

    @Test func aSourceWithNoLengthGetsItFromYouTube() async throws {
        let setup = try Setup()
        defer { setup.remove() }
        let source = Source(id: 2, songId: 1, youtubeId: "v", url: "https://www.youtube.com/watch?v=v", title: "Song")
        let youtube = FakeYouTube(videos: [source.url: VideoEntry(id: "v", title: "Song", duration: 12)])

        let result = try await Self.maker(setup, http: try Self.itunesHTTP(), youtube: youtube)
            .make(Self.request(source: source, start: 5, length: 30, audioFile: setup.songFile, folder: setup.clips)) { _, _ in }

        #expect(URL(filePath: result.output).lastPathComponent.hasSuffix("(0m05s, 7s).mp4"))
    }

    @Test func withNoSavedSongTheSongIsDownloaded() async throws {
        let setup = try Setup()
        defer { setup.remove() }
        let downloads = Downloads()

        let result = try await Self.maker(setup, http: try Self.itunesHTTP(), downloads: downloads)
            .make(Self.request(audioFile: nil, folder: setup.clips)) { _, _ in }

        #expect(downloads.videoIDs == ["v"])
        #expect(abs((result.seconds ?? 0) - 10) < 0.1)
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

        let result = try await Self.maker(setup, http: http, youtube: FakeYouTube(videos: [source.url: video]))
            .make(Self.request(song: Song(id: 1, artist: "Band", title: "Song"), source: source,
                               audioFile: setup.songFile, folder: setup.clips)) { _, _ in }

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
            try await Self.maker(setup, http: FakeHTTP([:]))
                .make(Self.request(song: Song(id: 1, artist: "Band", title: "Song"), source: source,
                                   audioFile: setup.songFile, folder: setup.clips)) { _, _ in }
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
}
