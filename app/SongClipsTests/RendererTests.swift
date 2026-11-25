import AVFoundation
import AppKit
import Testing
@testable import SongClips

/// The Swift renderer (issue #19): the frame view and the MP4 writer.
@Suite("Renderer")
struct RendererTests {
    /// A folder for one test. The caller deletes it.
    static func folder() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: "RendererTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// An AAC file with a 440 Hz tone, as the engine makes with `--no-video`.
    static func tone(seconds: Double, in folder: URL) throws -> URL {
        let url = folder.appending(path: "clip.m4a")
        let rate = 44_100.0
        let file = try AVAudioFile(forWriting: url, settings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: rate, AVNumberOfChannelsKey: 2,
        ])
        let frames = AVAudioFrameCount(seconds * rate)
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: frames))
        buffer.frameLength = frames
        for channel in 0..<Int(file.processingFormat.channelCount) {
            let data = buffer.floatChannelData![channel]
            for i in 0..<Int(frames) { data[i] = 0.3 * Float(sin(2 * .pi * 440 * Double(i) / rate)) }
        }
        try file.write(from: buffer)
        return url
    }

    /// A 600 × 600 cover with two colors.
    static func cover(in folder: URL) throws -> URL {
        let image = NSImage(size: NSSize(width: 600, height: 600), flipped: false) { rect in
            NSColor.systemBlue.setFill()
            rect.fill()
            NSColor.systemYellow.setFill()
            NSBezierPath(ovalIn: rect.insetBy(dx: 150, dy: 150)).fill()
            return true
        }
        let rep = try #require(image.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:)))
        let url = folder.appending(path: "cover.jpg")
        try #require(rep.representation(using: .jpeg, properties: [:])).write(to: url)
        return url
    }

    // MARK: Frame

    @MainActor @Test func theFrameHasTheSizeOfTheFormat() throws {
        for format in ClipFormat.allCases {
            let image = try #require(ClipFrame.image(ClipContent(art: nil, artist: "A", title: "S"), style: ClipStyle(format: format)))
            #expect(image.width == format.size.width)
            #expect(image.height == format.size.height)
        }
    }

    @Test func aLongTitleGetsASmallerFontThenAnEllipsis() {
        let short = FittedText.fit("Reckoner", font: .title, width: 940, start: 78)
        #expect(short.text == "Reckoner")
        #expect(short.font.pointSize == 78)

        let medium = FittedText.fit("Everything In Its Right Place (Live)", font: .title, width: 940, start: 78)
        #expect(medium.text == "Everything In Its Right Place (Live)")
        #expect(medium.font.pointSize < 78 && medium.font.pointSize > FittedText.minimumSize)
        #expect(FittedText.width(medium.text, medium.font) <= 940)

        let long = FittedText.fit(String(repeating: "Very long title ", count: 12), font: .title, width: 940, start: 78)
        #expect(long.font.pointSize == FittedText.minimumSize)
        #expect(long.text.hasSuffix("…"))
        #expect(FittedText.width(long.text, long.font) <= 940)
    }

    // MARK: Video

    @Test func theVideoHasTheFrameSizeAndTheLengthOfTheAudio() async throws {
        let folder = try Self.folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let audio = try Self.tone(seconds: 2.5, in: folder)
        let image = try #require(await ClipFrame.image(ClipContent(art: nil, artist: "A", title: "S"), style: ClipStyle(format: .square)))
        let output = folder.appending(path: "clip.mp4")

        let seconds = try await ClipRenderer.render(still: ClipRenderer.Frame(image: image), audio: audio, to: output)
        #expect(abs(seconds - 2.5) < 0.1)

        let asset = AVURLAsset(url: output)
        let video = try #require(try await asset.loadTracks(withMediaType: .video).first)
        let size = try await video.load(.naturalSize)
        #expect(size == CGSize(width: 1080, height: 1080))
        #expect(abs(try await video.load(.nominalFrameRate) - 30) < 0.5)
        let codec = try await video.load(.formatDescriptions).first.map(CMFormatDescriptionGetMediaSubType)
        #expect(codec == kCMVideoCodecType_H264)

        let sound = try #require(try await asset.loadTracks(withMediaType: .audio).first)
        let audioCodec = try await sound.load(.formatDescriptions).first.map(CMFormatDescriptionGetMediaSubType)
        #expect(audioCodec == kAudioFormatMPEG4AAC, "The AAC audio is copied, not encoded again")
        #expect(abs(try await asset.load(.duration).seconds - 2.5) < 0.1)
    }

    @Test func theMakeStepRendersFromTheEngineFilesAndDeletesTheAudio() async throws {
        let folder = try Self.folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let audio = try Self.tone(seconds: 1.2, in: folder)
        let cover = try Self.cover(in: folder)
        let output = folder.appending(path: "A - S (0m00s).mp4")
        let result = MakeClipResult(output: output.path, audio: audio.path, cover: cover.path)
        let request = MakeClipRequest(song: Song(id: 1, artist: "A", title: "S"),
                                      source: Source(id: 1, songId: 1, youtubeId: "x", url: "https://youtu.be/x", title: "S"),
                                      startSeconds: 0, lengthSeconds: 1.2, fadeIn: 0, fadeOut: 0, style: ClipStyle(),
                                      audioFile: nil, outputFolder: folder)
        let messages = Messages()
        let seconds = try await EngineAPI.renderVideo(request, result: result) { messages.add($0) }
        #expect(abs(seconds - 1.2) < 0.1)
        #expect(FileManager.default.fileExists(atPath: output.path))
        #expect(!FileManager.default.fileExists(atPath: audio.path), "The audio clip is deleted after the render")
        #expect(FileManager.default.fileExists(atPath: cover.path), "The cover stays for the posts")
        #expect(messages.all.first == "Rendering the video…")
        #expect(messages.all.last == "Rendering the video… 100 %")
    }

    @Test func withoutAudioTheMakeStepFails() async throws {
        let request = MakeClipRequest(song: Song(id: 1, artist: "A", title: "S"),
                                      source: Source(id: 1, songId: 1, youtubeId: "x", url: "https://youtu.be/x", title: "S"),
                                      startSeconds: 0, lengthSeconds: 1, fadeIn: 0, fadeOut: 0, style: ClipStyle(),
                                      audioFile: nil, outputFolder: FileManager.default.temporaryDirectory)
        await #expect(throws: EngineError.self) {
            _ = try await EngineAPI.renderVideo(request, result: MakeClipResult(output: "/nonexistent.mp4")) { _ in }
        }
    }

    final class Messages: @unchecked Sendable {
        private let lock = NSLock()
        private var list: [String] = []
        var all: [String] { lock.withLock { list } }
        func add(_ text: String) { lock.withLock { list.append(text) } }
    }
}
