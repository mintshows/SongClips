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
    /// The secondary label color at full strength, with no vibrancy.
    static var secondaryLabel: Color { Color(nsColor: .secondaryLabelColor) }
    /// The background of a text area.
    static var textAreaBackground: Color { Color(nsColor: .textBackgroundColor) }
    /// The ring around a control with keyboard focus.
    static var focusRing: Color { Color(nsColor: .keyboardFocusIndicatorColor) }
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
    /// The secondary label color at full strength, with no vibrancy.
    static var secondaryLabel: Color { Color(uiColor: .secondaryLabel) }
    /// The background of a text area.
    static var textAreaBackground: Color { Color(uiColor: .secondarySystemBackground) }
    /// The ring around a control with keyboard focus.
    static var focusRing: Color { .accentColor }
}
#endif

extension View {
    /// A checkbox: the system checkbox on the Mac, a square symbol on the iPhone.
    @ViewBuilder func checkboxToggle() -> some View {
        #if os(macOS)
        toggleStyle(.checkbox)
        #else
        toggleStyle(SquareCheckboxStyle())
        #endif
    }
}

#if os(iOS)
/// iOS has no checkbox style. A switch is too wide for a grid of short labels.
struct SquareCheckboxStyle: ToggleStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        Button {
            configuration.isOn.toggle()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: configuration.isOn ? "checkmark.square.fill" : "square")
                    .foregroundStyle(configuration.isOn && isEnabled ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                    .imageScale(.large)
                configuration.label
                    .foregroundStyle(isEnabled ? Color.primary : Color.secondary)
            }
        }
        .buttonStyle(.borderless)
        .accessibilityAddTraits(configuration.isOn ? .isSelected : [])
    }
}
#endif

/// Puts the text on the pasteboard.
func copy(_ text: String) {
    #if os(macOS)
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(text, forType: .string)
    #else
    UIPasteboard.general.string = text
    #endif
}
