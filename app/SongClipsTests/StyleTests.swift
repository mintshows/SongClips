import AVFoundation
import AppKit
import Testing
@testable import SongClips

/// The clip style (issue #20): the model, the layouts and the parts of the video that move.
@Suite("Style")
struct StyleTests {
    // MARK: Model

    @Test func theStyleGoesToJSONAndBack() {
        let style = ClipStyle(format: .landscape, layout: .vinyl, background: .gradient, artSize: .large,
                              font: .serif, highlight: .coral, progressBar: true)
        #expect(ClipStyle(json: style.json) == style)
        #expect(style.json.contains(#""layout":"vinyl""#))
    }

    @Test func anOldLookGetsTheDefaultStyleInItsFormat() {
        #expect(ClipStyle(json: #"{"format":"1:1"}"#) == ClipStyle(format: .square))
        #expect(ClipStyle(json: #"{"format":"9:16","layout":"hologram","font":42}"#) == ClipStyle(),
                "Unknown values get the default")
        #expect(ClipStyle(json: "not json") == nil)
        #expect(ClipStyle(json: nil) == nil)
    }

    @Test func theLibraryReadsTheStyleOfAClip() {
        func summary(look: String?) -> ClipSummary {
            ClipSummary(clip: Clip(id: 1, songId: 1, startSeconds: 0, lengthSeconds: 30, look: look),
                        song: Song(id: 1, artist: "A", title: "S"), source: nil,
                        renders: [Render(clipId: 1, kind: .video, format: "4:5", path: "clips/A/a.mp4")], posts: [])
        }
        let style = ClipStyle(format: .landscape, layout: .typeOnly)
        #expect(summary(look: style.json).style == style)
        #expect(abs(summary(look: style.json).aspectRatio - 16.0 / 9.0) < 0.001)
        #expect(summary(look: nil).style == ClipStyle(format: .portrait), "Without a look, the render gives the format")
        #expect(summary(look: nil).aspectRatio == 0.8)
    }

    @Test func theLastStyleIsRemembered() throws {
        let defaults = try #require(UserDefaults(suiteName: "StyleTests-\(UUID().uuidString)"))
        #expect(ClipStyleDefaults.load(from: defaults) == ClipStyle())
        let style = ClipStyle(format: .portrait, layout: .fullBleed, font: .rounded)
        ClipStyleDefaults.save(style, in: defaults)
        #expect(ClipStyleDefaults.load(from: defaults) == style)
    }

    @Test func theNewFormatsHaveTheirSizes() {
        #expect(ClipFormat.portrait.size == (1080, 1350))
        #expect(ClipFormat.landscape.size == (1920, 1080))
        #expect(ClipFormat.allCases.map(\.rawValue) == ["9:16", "4:5", "1:1", "16:9"])
    }

    // MARK: Layout

    @Test func theDefaultLayoutIsTheLayoutOfTheOldScripts() throws {
        // render_frame in songclip.py: art 860 at y 390 and title 70 below (9:16); art 620 at y 110
        // and title 50 below (1:1).
        let vertical = FrameGeometry(ClipStyle(format: .vertical))
        #expect(vertical.art == CGRect(x: 110, y: 390, width: 860, height: 860))
        #expect(vertical.titleTop == 1320, "\(vertical.titleTop)")
        #expect(vertical.titleSize == 78 && vertical.artistSize == 54 && vertical.textWidth == 940)

        let square = FrameGeometry(ClipStyle(format: .square))
        #expect(square.art == CGRect(x: 230, y: 110, width: 620, height: 620))
        #expect(square.titleTop == 780, "\(square.titleTop)")
        #expect(square.titleSize == 60 && square.artistSize == 42)
    }

    @Test func theArtSizeKeepsTheCenterOfTheArt() throws {
        for format in [ClipFormat.vertical, .portrait, .square, .landscape] {
            let medium = try #require(FrameGeometry(ClipStyle(format: format)).art)
            for size in [ClipStyle.ArtSize.small, .large] {
                let art = try #require(FrameGeometry(ClipStyle(format: format, artSize: size)).art)
                #expect(abs(art.midX - medium.midX) <= 1 && abs(art.midY - medium.midY) <= 1, "\(format) \(size)")
                #expect((art.width < medium.width) == (size == .small))
            }
        }
    }

    @Test func everyPartIsInsideTheFrame() throws {
        for format in ClipFormat.allCases {
            for layout in ClipStyle.Layout.allCases {
                for size in ClipStyle.ArtSize.allCases {
                    let geometry = FrameGeometry(ClipStyle(format: format, layout: layout, artSize: size))
                    let frame = CGRect(x: 0, y: 0, width: geometry.width, height: geometry.height)
                    if let art = geometry.art { #expect(frame.contains(art), "\(format) \(layout) \(size)") }
                    #expect(layout == .typeOnly ? geometry.art == nil : geometry.art != nil)
                    // The bottom of the artist line, with room for letters below the baseline.
                    let bottom = geometry.titleTop + geometry.titleSize + geometry.artistGap + geometry.artistSize * 1.3
                    #expect(geometry.titleTop > 0 && bottom < geometry.height, "\(format) \(layout) \(size)")
                    #expect(geometry.textLeft >= 70 && geometry.textLeft + geometry.textWidth <= geometry.width - 70)
                    if let art = geometry.art, layout != .fullBleed || format == .landscape {
                        // The text does not go over the art, except on full-bleed art in a square.
                        let text = CGRect(x: geometry.textLeft, y: geometry.titleTop, width: geometry.textWidth,
                                          height: bottom - geometry.titleTop)
                        #expect(!text.intersects(art), "\(format) \(layout) \(size)")
                    }
                }
            }
        }
    }

    @MainActor @Test func everyStyleDrawsAFrameOfTheFormatSize() throws {
        let content = ClipContent(art: Self.art(), artist: "Khruangbin", title: "Maria También")
        for format in ClipFormat.allCases {
            for layout in ClipStyle.Layout.allCases {
                let style = ClipStyle(format: format, layout: layout, background: layout == .vinyl ? .gradient : .blurredArt)
                let image = try #require(ClipFrame.image(content, style: style))
                #expect(image.width == format.size.width && image.height == format.size.height, "\(format) \(layout)")
            }
        }
    }

    @Test func otherFontsFitTheText() {
        for font in ClipStyle.FontChoice.allCases {
            let fitted = FittedText.fit("Everything In Its Right Place (Live in Paris)", font: .title, in: font, width: 940, start: 78)
            #expect(FittedText.width(fitted.text, fitted.font) <= 940, "\(font)")
        }
        #expect(ClipStyle.FontChoice.condensed.font(bold: true, size: 40).fontName == "AvenirNextCondensed-Bold")
        #expect(ClipStyle.FontChoice.sans.font(bold: false, size: 40).fontName == "AvenirNext-Medium")
    }

    // MARK: Colors

    /// Blue with a yellow circle.
    static func art() -> NSImage {
        NSImage(size: NSSize(width: 300, height: 300), flipped: false) { rect in
            NSColor(srgbRed: 0.1, green: 0.25, blue: 0.7, alpha: 1).setFill()
            rect.fill()
            NSColor(srgbRed: 1, green: 0.85, blue: 0.1, alpha: 1).setFill()
            NSBezierPath(ovalIn: rect.insetBy(dx: 100, dy: 100)).fill()
            return true
        }
    }

    @Test func thePaletteComesFromTheArt() {
        let palette = ArtPalette.from(Self.art().cgImage)
        let base = palette.base.hsb, accent = palette.accent.hsb
        #expect(base.hue > 0.55 && base.hue < 0.72, "The main color is the blue")
        #expect(accent.hue > 0.1 && accent.hue < 0.2, "The accent is the bright yellow")
        #expect(accent.brightness >= 0.9)
        #expect(ArtPalette.from(nil) == .neutral)
    }

    @Test func grayArtGetsTheNeutralPalette() {
        let gray = NSImage(size: NSSize(width: 50, height: 50), flipped: false) { rect in
            NSColor(white: 0.5, alpha: 1).setFill()
            rect.fill()
            return true
        }
        #expect(ArtPalette.from(gray.cgImage) == .neutral)
    }

    @Test func colorsGoToHSBAndBack() {
        for hex: UInt32 in [0xF2C14E, 0xFF7A45, 0x9CC6FF, 0x2F5D8A] {
            let color = RGB(hex: hex), hsb = color.hsb
            let back = RGB(hue: hsb.hue, saturation: hsb.saturation, brightness: hsb.brightness)
            #expect(abs(back.red - color.red) < 0.001 && abs(back.green - color.green) < 0.001 && abs(back.blue - color.blue) < 0.001)
        }
    }

    // MARK: Moving parts

    @MainActor @Test func aStillStyleHasNoMovingParts() throws {
        let scene = try #require(ClipFrame.scene(ClipContent(art: nil, artist: "A", title: "S"), style: ClipStyle()))
        #expect(scene.isStill)
    }

    @MainActor @Test func theRecordTurnsAndTheBarGrows() throws {
        // Red at the left, blue at the right, so a half turn changes the sides.
        let halves = NSImage(size: NSSize(width: 300, height: 300), flipped: false) { rect in
            NSColor.red.setFill()
            rect.fill()
            NSColor.blue.setFill()
            NSRect(x: 150, y: 0, width: 150, height: 300).fill()
            return true
        }
        let style = ClipStyle(format: .square, layout: .vinyl, background: .solid, highlight: .coral, progressBar: true)
        let scene = try #require(ClipFrame.scene(ClipContent(art: halves, artist: "A", title: "S"), style: style))
        let record = try #require(scene.record)
        #expect(!scene.isStill)
        #expect(record.disc.width == Int(record.rect.width))

        let start = try Self.pixels(scene, seconds: 0, part: 0)
        let half = try Self.pixels(scene, seconds: ClipFrame.secondsPerTurn / 2, part: 0.5)
        let x = Int(record.rect.midX), y = Int(record.rect.midY)
        #expect(Self.color(start, x: x, y: y) == Self.color(half, x: x, y: y), "The center hole does not move")
        let right = Self.color(start, x: x + 60, y: y), left = Self.color(start, x: x - 60, y: y)
        #expect(right[2] > 150 && right[0] < 80, "At the start the right side of the label is blue")
        #expect(left[0] > 150 && left[2] < 80)
        #expect(Self.color(half, x: x + 60, y: y) == left, "After half a turn the red side is at the right")

        // The bar: nothing at the start, half of the width at the middle.
        let barY = Int(FrameGeometry(style).bar.midY)
        #expect(Self.color(half, x: 100, y: barY) == Self.color(half, x: 400, y: barY))
        #expect(Self.color(half, x: 100, y: barY) != Self.color(half, x: 900, y: barY))
        #expect(Self.color(start, x: 100, y: barY) == Self.color(start, x: 900, y: barY))
    }

    @Test func aMovingSceneMakesAVideo() async throws {
        let folder = try RendererTests.folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let audio = try RendererTests.tone(seconds: 1, in: folder)
        let style = ClipStyle(format: .landscape, layout: .vinyl, progressBar: true)
        let scene = try #require(await ClipFrame.scene(ClipContent(art: Self.art(), artist: "A", title: "S"), style: style))
        let output = folder.appending(path: "clip.mp4")

        let seconds = try await ClipRenderer.render(scene, audio: audio, to: output)
        #expect(abs(seconds - 1) < 0.1)
        let video = try #require(try await AVURLAsset(url: output).loadTracks(withMediaType: .video).first)
        #expect(try await video.load(.naturalSize) == CGSize(width: 1920, height: 1080))
    }

    /// One frame of the scene as RGBA bytes, top row first.
    static func pixels(_ scene: ClipRenderer.Scene, seconds: Double, part: Double) throws -> [UInt8] {
        let width = scene.still.width, height = scene.still.height
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let context = try #require(CGContext(data: &bytes, width: width, height: height, bitsPerComponent: 8,
                                             bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        scene.draw(in: context, seconds: seconds, part: part)
        return bytes
    }

    static func color(_ bytes: [UInt8], x: Int, y: Int, width: Int = 1080) -> [UInt8] {
        let i = (y * width + x) * 4
        return Array(bytes[i..<i + 3])
    }

    @MainActor @Test func aShortInspectorShowsTheTemplatesInOneRow() {
        #expect(StyleView.templateColumns(forHeight: 550) == 4, "The editor at its minimum size")
        #expect(StyleView.templateColumns(forHeight: 900) == 2)
        #expect(StyleView.templateColumns(forHeight: .infinity) == 2, "Before the first layout, and on the Make screen")
        #expect(ClipStyle.Layout.allCases.count == 4, "One row has room for all templates")
    }
}
