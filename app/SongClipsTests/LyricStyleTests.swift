import AVFoundation
import AppKit
import Testing
@testable import SongClips

/// Lyric styles in the video (issue #26).
@Suite("Lyric styles")
struct LyricStyleTests {
    private let lines = [
        TimedLyric(id: 0, start: 1, end: 4, text: "Hello there world"),
        TimedLyric(id: 1, start: 4, end: 7, text: "Second line"),
        TimedLyric(id: 3, start: 9, end: 12, text: "After a pause"),
    ]

    private func layer(_ style: ClipStyle.LyricStyle, format: ClipFormat = .square) -> LyricsLayer {
        let content = ClipContent(art: nil, artist: "A", title: "S", lyrics: lines)
        return ClipFrame.lyricsLayer(content, style: ClipStyle(format: format, lyrics: style))!
    }

    // MARK: Style

    @Test func theLyricStyleIsKeptInTheLook() {
        let style = ClipStyle(layout: .vinyl, lyrics: .karaoke)
        #expect(ClipStyle(json: style.json) == style)
        #expect(ClipStyle(json: #"{"format":"1:1"}"#)?.lyrics == ClipStyle.LyricStyle.none, "Older clips have no lyrics")
        #expect(ClipStyle(json: #"{"lyrics":"opera"}"#)?.lyrics == ClipStyle.LyricStyle.none)
    }

    @Test func noLayerWithoutLyricsOrWithTheNoneStyle() {
        let content = ClipContent(art: nil, artist: "A", title: "S", lyrics: lines)
        #expect(ClipFrame.lyricsLayer(content, style: ClipStyle()) == nil)
        #expect(ClipFrame.lyricsLayer(ClipContent(art: nil, artist: "A", title: "S"), style: ClipStyle(lyrics: .line)) == nil)
    }

    // MARK: Words

    @Test func wordTimesShareTheLineByLetters() {
        let words = lines[0].words
        #expect(words.map { ("Hello there world" as NSString).substring(with: $0.range) } == ["Hello", "there", "world"])
        #expect(words[0].start == 1)
        #expect(abs(words[2].end - lines[0].sungEnd) < 0.0001)
        #expect(words[0].end == words[1].start)
        // 15 letters at 0.08 s = 1.2 s, less than 90 % of the 3 s line.
        #expect(abs(lines[0].sungEnd - 2.2) < 0.0001)
    }

    @Test func linesInTheClipStartFromTheClip() {
        let song = [TimedLyric(id: 0, start: 58, end: 64, text: "A"), TimedLyric(id: 1, start: 64, end: 70, text: "B"),
                    TimedLyric(id: 2, start: 100, end: 104, text: "C")]
        let clip = song.inClip(start: 60, length: 15)
        #expect(clip.map(\.text) == ["A", "B"])
        #expect(clip[0].start == -2, "A line that started before the clip is kept")
        #expect(clip[1].start == 4)
    }

    @Test @MainActor func theMakeModelGivesTheLinesOfTheClip() throws {
        let database = try AppDatabase.inMemory()
        let song = try database.saveSong(Song(artist: "A", title: "S"))
        let source = try database.saveSource(Source(songId: song.id!, youtubeId: "v", url: "https://youtu.be/v", title: "V"))
        try database.saveLyrics(SongLyrics(songId: song.id!, editedText: "[00:10.00]One\n[00:20.00]Two\n[00:40.00]Three"))
        try database.setLyricsOffset(sourceId: source.id!, seconds: 1)
        let draft = ClipDraft(songId: song.id!, sourceId: source.id!, title: "S", artist: "A",
                              startSeconds: 15, lengthSeconds: 15, fadeIn: 0, fadeOut: 0)
        let clip = MakeModel.lyricLines(for: draft, database: database)
        #expect(clip.map(\.text) == ["One", "Two"])
        #expect(clip.map(\.start) == [-4, 6], "The lines move by the timing of the source")
    }

    // MARK: Timing

    @Test func theLineThatShowsFollowsTheTime() {
        let layer = layer(.line)
        #expect(layer.lineIndex(at: 0.5) == nil)
        #expect(layer.lineIndex(at: 1.5) == 0)
        #expect(layer.lineIndex(at: 4) == 1)
        #expect(layer.lineIndex(at: 8) == nil, "Nothing shows in a pause")
    }

    @Test func aLineFadesInAndOutBeforeAPause() {
        let layer = layer(.line)
        #expect(layer.opacity(of: 0, at: 1) == 0)
        #expect(layer.opacity(of: 0, at: 1.5) == 1)
        #expect(layer.opacity(of: 0, at: 3.99) == 1, "No fade out when the next line follows")
        #expect(layer.opacity(of: 1, at: 6.99) < 0.1, "A fade out before the pause")
        #expect(self.layer(.wordByWord).opacity(of: 0, at: 1) == 1)
    }

    @Test func aLineGoesAwayAfterItIsSung() {
        // In LRC this line lasts 18 s, through an instrumental part.
        let long = TimedLyric(id: 0, start: 0, end: 18, text: "Why should I stay?")
        #expect(LyricsLayer.visibleEnd(of: long) == long.sungEnd + LyricsLayer.holdSeconds)
        let layer = LyricsLayer(lines: [long], style: .line, font: .sans, highlight: RGB(hex: 0xFFFFFF),
                                rect: CGRect(x: 0, y: 0, width: 900, height: 200), size: 60, centered: true)
        #expect(layer.lineIndex(at: 3) == 0)
        #expect(layer.lineIndex(at: 10) == nil)
    }

    @Test func theTypewriterShowsMoreLettersOverTime() {
        let layer = layer(.typewriter)
        #expect(layer.typedLength(of: lines[0], at: 1) == 0)
        let middle = layer.typedLength(of: lines[0], at: 1.6)
        #expect(middle > 3 && middle < 17)
        #expect(layer.typedLength(of: lines[0], at: 2.5) == 17)
    }

    // MARK: Drawing

    /// The share of pixels in the lyrics area that differ between two frames.
    private func changed(_ a: CGImage, _ b: CGImage, in rect: CGRect) -> Double {
        func pixels(_ image: CGImage) -> [UInt8] {
            var data = [UInt8](repeating: 0, count: image.width * image.height * 4)
            let context = CGContext(data: &data, width: image.width, height: image.height, bitsPerComponent: 8,
                                    bytesPerRow: image.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            return data
        }
        let pa = pixels(a), pb = pixels(b)
        var count = 0, total = 0
        for y in Int(rect.minY)..<Int(rect.maxY) {
            for x in stride(from: Int(rect.minX), to: Int(rect.maxX), by: 2) {
                let i = (y * a.width + x) * 4
                total += 1
                if abs(Int(pa[i]) - Int(pb[i])) + abs(Int(pa[i + 1]) - Int(pb[i + 1])) + abs(Int(pa[i + 2]) - Int(pb[i + 2])) > 30 { count += 1 }
            }
        }
        return Double(count) / Double(max(total, 1))
    }

    private func frame(_ scene: ClipRenderer.Scene, at seconds: Double) throws -> CGImage {
        let buffer = try ClipRenderer.pixelBuffer(from: scene.still)
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        let context = try #require(CGContext(
            data: CVPixelBufferGetBaseAddress(buffer), width: scene.still.width, height: scene.still.height, bitsPerComponent: 8,
            bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue))
        scene.draw(in: context, seconds: seconds, part: 0)
        return try #require(context.makeImage())
    }

    @Test @MainActor func eachStyleDrawsInItsAreaOnlyWhileALinePlays() throws {
        for lyrics in ClipStyle.LyricStyle.allCases where lyrics != .none {
            for format in ClipFormat.allCases {
                let style = ClipStyle(format: format, lyrics: lyrics)
                let content = ClipContent(art: nil, artist: "Artist", title: "Song", lyrics: lines)
                let scene = try #require(ClipFrame.scene(content, style: style))
                #expect(!scene.isStill)
                let area = FrameGeometry(style).lyrics
                let pause = try frame(scene, at: 8)
                let sung = try frame(scene, at: 2.4)
                #expect(changed(pause, try frame(scene, at: 0.5), in: area) == 0, "\(lyrics) \(format): nothing before the first line")
                #expect(changed(pause, sung, in: area) > 0.005, "\(lyrics) \(format): the line shows")
                let outside = CGRect(x: 0, y: 0, width: CGFloat(scene.still.width), height: max(0, area.minY - 30))
                #expect(changed(pause, sung, in: outside) == 0, "\(lyrics) \(format): nothing above the area")
            }
        }
    }

    @Test func theLyricsAreaIsInsideTheFrameAndUnderTheText() {
        for layout in ClipStyle.Layout.allCases {
            for format in ClipFormat.allCases {
                let geometry = FrameGeometry(ClipStyle(format: format, layout: layout, lyrics: .line))
                let frame = CGRect(x: 0, y: 0, width: geometry.width, height: geometry.height)
                #expect(frame.contains(geometry.lyrics), "\(layout) \(format)")
                #expect(geometry.lyrics.height >= 70, "\(layout) \(format)")
                let text = CGRect(x: geometry.textLeft, y: geometry.titleTop, width: geometry.textWidth,
                                  height: geometry.artistBottom - geometry.titleTop)
                #expect(!geometry.lyrics.intersects(text), "\(layout) \(format): the lyrics do not cover the title")
            }
        }
    }

    @Test @MainActor func aVideoWithLyricsIsWritten() async throws {
        let folder = try RendererTests.folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let audio = try RendererTests.tone(seconds: 3, in: folder)
        let content = ClipContent(art: nil, artist: "A", title: "S", lyrics: lines)
        let scene = try #require(ClipFrame.scene(content, style: ClipStyle(format: .square, lyrics: .karaoke)))
        let output = folder.appending(path: "clip.mp4")
        let seconds = try await ClipRenderer.render(scene, audio: audio, to: output)
        #expect(abs(seconds - 3) < 0.1)
        let tracks = try await AVURLAsset(url: output).loadTracks(withMediaType: .video)
        #expect(tracks.count == 1)
    }
}
