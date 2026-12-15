import SwiftUI
import ImageIO
import UniformTypeIdentifiers

/// An image file from the user, as the background of the video or in place of the album art
/// (issue #21). The app keeps a copy in the library, so the clip can be made again later.
struct OwnImage: Codable, Hashable, Sendable {
    enum Use: String, Codable, CaseIterable, Identifiable, Sendable {
        /// The image fills the frame behind the art and the text.
        case background
        /// The image is shown in place of the album art.
        case cover

        var id: String { rawValue }

        var label: String {
            switch self {
            case .background: "Background"
            case .cover: "Cover art"
            }
        }
    }

    /// The copy in the library, for example "images/<uuid>.jpg".
    var path: String
    /// The name of the file that the user chose, for the screens.
    var name: String
    var use: Use = .background

    /// The long side of the copy, in pixels. A 16:9 frame is 1920 pixels wide.
    static let maximumSide = 2400

    struct Failed: LocalizedError {
        var errorDescription: String? { "The file is not an image that the app can read." }
    }

    /// Copies an image file into `images/` of the library as a JPEG. The copy is turned as the
    /// photo says (EXIF orientation) and is at most `maximumSide` pixels on its long side.
    static func importFile(_ file: URL, use: Use = .background, supportFolder: URL = AppInfo.supportFolder) throws -> OwnImage {
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceCreateThumbnailWithTransform: true,
                  kCGImageSourceThumbnailMaxPixelSize: maximumSide,
              ] as CFDictionary) else { throw Failed() }
        let folder = supportFolder.appending(path: "images", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = "\(UUID().uuidString).jpg"
        let output = folder.appending(path: name)
        guard let destination = CGImageDestinationCreateWithURL(output as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else {
            throw Failed()
        }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw Failed() }
        return OwnImage(path: "images/\(name)", name: file.lastPathComponent, use: use)
    }

    /// The image from the library. Nil when the file is missing.
    func load(supportFolder: URL = AppInfo.supportFolder) -> PlatformImage? {
        PlatformImage(contentsOf: supportFolder.appending(path: path))
    }
}
