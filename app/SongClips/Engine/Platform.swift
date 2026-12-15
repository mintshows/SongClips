import SwiftUI

// The names for images, fonts and colors on the Mac (AppKit) and on the iPhone (UIKit), so that the
// engine builds for both (#205). SwiftUI brings in AppKit on the Mac and UIKit on the iPhone.

#if os(macOS)
typealias PlatformImage = NSImage
typealias PlatformFont = NSFont
typealias PlatformColor = NSColor

extension NSImage {
    var cgImage: CGImage? { cgImage(forProposedRect: nil, context: nil, hints: nil) }
}

extension NSColor {
    static func srgb(red: Double, green: Double, blue: Double) -> NSColor {
        NSColor(srgbRed: red, green: green, blue: blue, alpha: 1)
    }
}

extension NSFont {
    /// The system font in a design (serif or rounded), or the plain system font.
    static func system(size: CGFloat, weight: Weight, design: NSFontDescriptor.SystemDesign) -> NSFont {
        let system = NSFont.systemFont(ofSize: size, weight: weight)
        return system.fontDescriptor.withDesign(design).flatMap { NSFont(descriptor: $0, size: size) } ?? system
    }
}

extension Image {
    init(platformImage: NSImage) { self.init(nsImage: platformImage) }
}

extension Color {
    init(platformColor: NSColor) { self.init(nsColor: platformColor) }
}
#else
typealias PlatformImage = UIImage
typealias PlatformFont = UIFont
typealias PlatformColor = UIColor

extension UIImage {
    /// The same call as NSImage(contentsOf:).
    convenience init?(contentsOf url: URL) {
        self.init(contentsOfFile: url.path)
    }
}

extension UIColor {
    static func srgb(red: Double, green: Double, blue: Double) -> UIColor {
        // UIColor uses the extended sRGB space, which is sRGB for values from 0 to 1.
        UIColor(red: red, green: green, blue: blue, alpha: 1)
    }
}

extension UIFont {
    /// The system font in a design (serif or rounded), or the plain system font.
    static func system(size: CGFloat, weight: Weight, design: UIFontDescriptor.SystemDesign) -> UIFont {
        let system = UIFont.systemFont(ofSize: size, weight: weight)
        return system.fontDescriptor.withDesign(design).map { UIFont(descriptor: $0, size: size) } ?? system
    }
}

extension Image {
    init(platformImage: UIImage) { self.init(uiImage: platformImage) }
}

extension Color {
    init(platformColor: UIColor) { self.init(uiColor: platformColor) }
}
#endif
