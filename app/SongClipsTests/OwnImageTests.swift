import AppKit
import Testing
@testable import SongClips

/// The image file of the user (issue #21): the copy in the library, the style and the frame.
@Suite("Your own image")
struct OwnImageTests {
    static func folder() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: "OwnImageTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// A PNG file of one color.
    static func png(_ color: NSColor, width: Int, height: Int, in folder: URL, name: String = "photo.png") throws -> URL {
        // Exact pixels: an NSImage would use the scale of the screen.
        let context = try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                             space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(color.cgColor)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let rep = NSBitmapImageRep(cgImage: try #require(context.makeImage()))
        let url = folder.appending(path: name)
        try #require(rep.representation(using: .png, properties: [:])).write(to: url)
        return url
    }

    static func solid(_ color: NSColor) -> NSImage {
        NSImage(size: NSSize(width: 200, height: 200), flipped: false) { rect in
            color.setFill()
            rect.fill()
            return true
        }
    }

    // MARK: Library copy

    @Test func theImageIsCopiedIntoTheLibraryAsASmallerJPEG() throws {
        let folder = try Self.folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = try Self.png(.red, width: 3000, height: 1000, in: folder, name: "Harbor Night.png")

        let own = try OwnImage.importFile(file, use: .cover, supportFolder: folder)
        #expect(own.name == "Harbor Night.png")
        #expect(own.use == .cover)
        #expect(own.path.hasPrefix("images/") && own.path.hasSuffix(".jpg"))
        let copy = try #require(own.load(supportFolder: folder)?.cgImage)
        #expect(copy.width == OwnImage.maximumSide)
        #expect(copy.height == OwnImage.maximumSide / 3)
        #expect(FileManager.default.fileExists(atPath: file.path), "The original file stays")
    }

    @Test func aSmallImageKeepsItsSize() throws {
        let folder = try Self.folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let own = try OwnImage.importFile(try Self.png(.blue, width: 640, height: 800, in: folder), supportFolder: folder)
        let copy = try #require(own.load(supportFolder: folder)?.cgImage)
        #expect(copy.width == 640 && copy.height == 800)
    }

    @Test func aFileThatIsNotAnImageIsRefused() throws {
        let folder = try Self.folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let text = folder.appending(path: "notes.txt")
        try "hello".write(to: text, atomically: true, encoding: .utf8)
        #expect(throws: OwnImage.Failed.self) { try OwnImage.importFile(text, supportFolder: folder) }
        #expect(OwnImage(path: "images/missing.jpg", name: "x").load(supportFolder: folder) == nil)
    }

    // MARK: Style

    @Test func theStyleKeepsTheImage() {
        let image = OwnImage(path: "images/A.jpg", name: "a.png", use: .cover)
        let style = ClipStyle(layout: .vinyl, ownImage: image)
        #expect(ClipStyle(json: style.json) == style)
        #expect(ClipStyle(json: #"{"format":"4:5","layout":"vinyl"}"#)?.ownImage == nil)
    }

    @Test func theBackgroundFollowsTheUse() {
        var style = ClipStyle(background: .gradient)
        style.setOwnImage(OwnImage(path: "images/A.jpg", name: "a.png", use: .background))
        #expect(style.background == .ownImage)
        #expect(style.usesOwnBackground && !style.usesOwnCover)

        style.setOwnImage(OwnImage(path: "images/A.jpg", name: "a.png", use: .cover))
        #expect(style.background == .blurredArt, "The image cannot be the background and the cover")
        #expect(style.usesOwnCover && !style.usesOwnBackground)

        style.background = .solid
        style.setOwnImage(nil)
        #expect(style.background == .solid)
        style.setOwnImage(OwnImage(path: "images/A.jpg", name: "a.png", use: .background))
        style.setOwnImage(nil)
        #expect(style.background == .blurredArt, "Without the image, its background is the blurred art")
    }

    @Test func theCoverAndItsColorsComeFromTheImageOnlyForTheCoverUse() {
        let art = Self.solid(.blue), own = Self.solid(.orange)
        let content = ClipContent(art: art, artist: "A", title: "S", ownImage: own)
        let cover = ClipStyle(ownImage: OwnImage(path: "p", name: "n", use: .cover))
        let background = ClipStyle(background: .ownImage, ownImage: OwnImage(path: "p", name: "n", use: .background))
        #expect(content.cover(for: cover) === own)
        #expect(content.cover(for: background) === art)
        #expect(content.palette(for: cover) == content.ownPalette)
        #expect(content.palette(for: background) == content.palette)
        #expect(ClipContent(art: art, artist: "A", title: "S").cover(for: cover) === art, "A missing image gives the album art")
    }

    // MARK: Cover file

    @Test func theCoverFileBecomesTheImageOfTheUser() throws {
        let folder = try Self.folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let own = try OwnImage.importFile(try Self.png(.red, width: 300, height: 200, in: folder), supportFolder: folder)
        let albumArt = try Self.png(.blue, width: 100, height: 100, in: folder, name: "A - S.jpg")
        let output = folder.appending(path: "A - S.mp4")

        for use in OwnImage.Use.allCases {
            var result = MakeClipResult(output: output.path, cover: albumArt.path)
            var style = ClipStyle()
            style.setOwnImage(OwnImage(path: own.path, name: own.name, use: use))
            EngineAPI.useOwnCover(style, result: &result, supportFolder: folder)
            #expect(result.cover == albumArt.path, "The cover keeps its name")
            let cover = try #require(NSImage(contentsOf: albumArt)?.cgImage)
            #expect(cover.width == 300 && cover.height == 200, "\(use): the cover is the image of the user")
        }
    }

    @Test func withoutTheImageTheCoverIsTheAlbumArt() throws {
        let folder = try Self.folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let albumArt = try Self.png(.blue, width: 100, height: 100, in: folder, name: "A - S.jpg")
        var result = MakeClipResult(output: folder.appending(path: "A - S.mp4").path, cover: albumArt.path)

        EngineAPI.useOwnCover(ClipStyle(), result: &result, supportFolder: folder)
        EngineAPI.useOwnCover(ClipStyle(ownImage: OwnImage(path: "images/missing.jpg", name: "x")), result: &result,
                              supportFolder: folder)
        #expect(result.cover == albumArt.path)
        #expect(try #require(NSImage(contentsOf: albumArt)?.cgImage).width == 100)
    }

    @Test func thePostsDescribeThePicture() {
        var thread = ClipThread(caption: "c", video: URL(filePath: "/v.mp4"), reply: "links", cover: URL(filePath: "/c.jpg"),
                                artist: "A", title: "S")
        #expect(thread.coverAlt == "Album art for \"S\" by A.")
        thread.ownImage = .background
        #expect(thread.coverAlt == "Picture for \"S\" by A.")
        #expect(thread.videoAlt.hasSuffix("shown over the album art."))
        thread.ownImage = .cover
        #expect(thread.videoAlt == "Audio clip of \"S\" by A, shown over a picture.")
    }

    // MARK: Frame

    @MainActor @Test func theImageIsTheBackgroundOrTheCover() throws {
        let content = ClipContent(art: Self.solid(.blue), artist: "A", title: "S", ownImage: Self.solid(.red))

        let background = ClipStyle(format: .square, layout: .typeOnly, background: .ownImage,
                                   ownImage: OwnImage(path: "p", name: "n", use: .background))
        let corner = try Self.pixel(ClipFrame.image(content, style: background), x: 10, y: 10)
        #expect(corner.red > 120 && corner.blue < 40, "Red, with the dark overlay: \(corner)")

        let cover = ClipStyle(format: .square, ownImage: OwnImage(path: "p", name: "n", use: .cover))
        let art = try #require(FrameGeometry(cover).art)
        let middle = try Self.pixel(ClipFrame.image(content, style: cover), x: Int(art.midX), y: Int(art.midY))
        #expect(middle.red > 200 && middle.blue < 40, "The art place shows the red image: \(middle)")

        let album = try Self.pixel(ClipFrame.image(content, style: ClipStyle(format: .square)), x: Int(art.midX), y: Int(art.midY))
        #expect(album.blue > 200 && album.red < 60, "Without the image the art is the album art: \(album)")
    }

    static func pixel(_ image: CGImage?, x: Int, y: Int) throws -> (red: Int, green: Int, blue: Int) {
        let image = try #require(image)
        let rep = NSBitmapImageRep(cgImage: image)
        let color = try #require(rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB))
        return (Int(color.redComponent * 255), Int(color.greenComponent * 255), Int(color.blueComponent * 255))
    }
}
