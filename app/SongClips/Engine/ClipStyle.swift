import AppKit
import CoreGraphics

// The look of a clip video (issue #20): the template, the background, the art size, the font,
// the highlight color and the format. The clip keeps its style as JSON in `Clip.look`, so the
// app can make the clip again (#23). Saved templates (#22) are named styles.

struct ClipStyle: Codable, Equatable, Hashable, Sendable {
    enum Layout: String, Codable, CaseIterable, Identifiable, Sendable {
        /// The art in the middle over a blurred copy of itself. The look of the old scripts.
        case blurredCover
        /// The art across the top, the text at the bottom left.
        case fullBleed
        /// The art as the label of a turning record.
        case vinyl
        /// Large text, no art.
        case typeOnly

        var id: String { rawValue }

        var label: String {
            switch self {
            case .blurredCover: "Blurred cover"
            case .fullBleed: "Full-bleed art"
            case .vinyl: "Vinyl"
            case .typeOnly: "Type only"
            }
        }

        /// True when the art size setting changes this layout.
        var usesArtSize: Bool { self == .blurredCover || self == .vinyl }
    }

    enum Background: String, Codable, CaseIterable, Identifiable, Sendable {
        case blurredArt, solid, gradient
        /// The image file of the user (`ownImage` with the background use).
        case ownImage

        var id: String { rawValue }

        var label: String {
            switch self {
            case .blurredArt: "Blurred art"
            case .solid: "Solid"
            case .gradient: "Gradient"
            case .ownImage: "Your image"
            }
        }
    }

    enum ArtSize: String, Codable, CaseIterable, Identifiable, Sendable {
        case small = "s", medium = "m", large = "l"

        var id: String { rawValue }
        var label: String { rawValue.uppercased() }

        /// The art size as a part of the medium size.
        var factor: CGFloat {
            switch self {
            case .small: 0.78
            case .medium: 1
            case .large: 1.12
            }
        }
    }

    enum FontChoice: String, Codable, CaseIterable, Identifiable, Sendable {
        /// Avenir Next, the font of the old scripts.
        case sans
        /// New York.
        case serif
        /// SF Pro Rounded.
        case rounded
        /// Avenir Next Condensed.
        case condensed

        var id: String { rawValue }

        var label: String {
            switch self {
            case .sans: "Sans"
            case .serif: "Serif"
            case .rounded: "Rounded"
            case .condensed: "Condensed"
            }
        }

        /// The bold font for the title, or the medium font for the artist.
        func font(bold: Bool, size: CGFloat) -> NSFont {
            switch self {
            case .sans, .condensed:
                let family = self == .sans ? "AvenirNext" : "AvenirNextCondensed"
                return NSFont(name: "\(family)-\(bold ? "Bold" : "Medium")", size: size)
                    ?? .systemFont(ofSize: size, weight: bold ? .bold : .medium)
            case .serif, .rounded:
                let system = NSFont.systemFont(ofSize: size, weight: bold ? .bold : .medium)
                let design: NSFontDescriptor.SystemDesign = self == .serif ? .serif : .rounded
                return system.fontDescriptor.withDesign(design).flatMap { NSFont(descriptor: $0, size: size) } ?? system
            }
        }
    }

    enum Highlight: String, Codable, CaseIterable, Identifiable, Sendable {
        /// A bright color from the album art.
        case fromArt
        case coral, sky, white

        var id: String { rawValue }

        var label: String {
            switch self {
            case .fromArt: "From the art"
            case .coral: "Coral"
            case .sky: "Sky blue"
            case .white: "White"
            }
        }

        func color(in palette: ArtPalette) -> RGB {
            switch self {
            case .fromArt: palette.accent
            case .coral: RGB(hex: 0xFF7A45)
            case .sky: RGB(hex: 0x9CC6FF)
            case .white: RGB(red: 1, green: 1, blue: 1)
            }
        }
    }

    /// How the lyrics show in the video (issue #26).
    enum LyricStyle: String, Codable, CaseIterable, Identifiable, Sendable {
        case none
        /// The line that is sung now.
        case line
        /// The line that is sung now. Each word takes the highlight color when it is sung. The next line is under it.
        case karaoke
        /// The letters of the line come one by one, as the line is sung.
        case typewriter
        /// One large word at a time.
        case wordByWord
        /// The line on a dark bar, as subtitles.
        case subtitleBar

        var id: String { rawValue }

        var label: String {
            switch self {
            case .none: "None"
            case .line: "Line"
            case .karaoke: "Karaoke"
            case .typewriter: "Typewriter"
            case .wordByWord: "Word by word"
            case .subtitleBar: "Subtitle bar"
            }
        }
    }

    var format: ClipFormat = .vertical
    var layout: Layout = .blurredCover
    var background: Background = .blurredArt
    var artSize: ArtSize = .medium
    var font: FontChoice = .sans
    var highlight: Highlight = .fromArt
    /// A thin bar at the bottom that grows while the clip plays, in the highlight color.
    var progressBar = false
    /// An image file of the user, as the background or in place of the album art.
    var ownImage: OwnImage?
    var lyrics: LyricStyle = .none

    init(format: ClipFormat = .vertical, layout: Layout = .blurredCover, background: Background = .blurredArt,
         artSize: ArtSize = .medium, font: FontChoice = .sans, highlight: Highlight = .fromArt, progressBar: Bool = false,
         ownImage: OwnImage? = nil, lyrics: LyricStyle = .none) {
        self.format = format
        self.layout = layout
        self.background = background
        self.artSize = artSize
        self.font = font
        self.highlight = highlight
        self.progressBar = progressBar
        self.ownImage = ownImage
        self.lyrics = lyrics
    }

    /// True when the frame shows the image of the user in place of the album art.
    var usesOwnCover: Bool { ownImage?.use == .cover }

    /// True when the frame shows the image of the user as the background.
    var usesOwnBackground: Bool { background == .ownImage && ownImage?.use == .background }

    /// Sets the image of the user and its use. The background follows the use.
    mutating func setOwnImage(_ image: OwnImage?) {
        ownImage = image
        if image?.use == .background {
            background = .ownImage
        } else if background == .ownImage {
            background = .blurredArt
        }
    }

    // MARK: JSON

    /// A value that is missing or unknown gets the default. Clips made before this issue have
    /// only the format.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func value<T: RawRepresentable>(_ key: CodingKeys, _ fallback: T) -> T where T.RawValue == String {
            (try? c.decodeIfPresent(String.self, forKey: key)).flatMap { $0 }.flatMap(T.init(rawValue:)) ?? fallback
        }
        format = value(.format, .vertical)
        layout = value(.layout, .blurredCover)
        background = value(.background, .blurredArt)
        artSize = value(.artSize, .medium)
        font = value(.font, .sans)
        highlight = value(.highlight, .fromArt)
        progressBar = (try? c.decodeIfPresent(Bool.self, forKey: .progressBar)).flatMap { $0 } ?? false
        ownImage = (try? c.decodeIfPresent(OwnImage.self, forKey: .ownImage)).flatMap { $0 }
        lyrics = value(.lyrics, .none)
    }

    /// The name of the change from `old` to this style, for Edit › Undo (issue #67).
    func changeName(from old: ClipStyle) -> String {
        if ownImage != old.ownImage { return ownImage == nil ? "Remove Image" : "Change Image" }
        let changes: [(Bool, String)] = [
            (format != old.format, "Change Format"),
            (layout != old.layout, "Change Template"),
            (background != old.background, "Change Background"),
            (artSize != old.artSize, "Change Art Size"),
            (font != old.font, "Change Font"),
            (highlight != old.highlight, "Change Highlight"),
            (progressBar != old.progressBar, "Progress Bar"),
            (lyrics != old.lyrics, "Change Lyrics Style"),
        ]
        let names = changes.filter(\.0).map(\.1)
        return names.count == 1 ? names[0] : "Change Look"
    }

    var json: String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return (try? encoder.encode(self)).map { String(decoding: $0, as: UTF8.self) } ?? #"{"format":"\#(format.rawValue)"}"#
    }

    init?(json: String?) {
        guard let data = json?.data(using: .utf8), let style = try? JSONDecoder().decode(ClipStyle.self, from: data) else { return nil }
        self = style
    }
}

/// The style of the last clip. The next clip starts with it.
enum ClipStyleDefaults {
    static let key = "clipStyle"

    static func load(from defaults: UserDefaults = .standard) -> ClipStyle {
        ClipStyle(json: defaults.string(forKey: key)) ?? ClipStyle()
    }

    static func save(_ style: ClipStyle, in defaults: UserDefaults = .standard) {
        defaults.set(style.json, forKey: key)
    }
}

// MARK: - Colors

/// A color in sRGB, with values from 0 to 1.
struct RGB: Equatable, Hashable, Sendable {
    var red: Double
    var green: Double
    var blue: Double

    init(red: Double, green: Double, blue: Double) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }

    /// How light the color looks, from 0 to 1 (BT.709 weights).
    var luma: Double { 0.2126 * red + 0.7152 * green + 0.0722 * blue }

    var nsColor: NSColor { NSColor(srgbRed: red, green: green, blue: blue, alpha: 1) }
    var cgColor: CGColor { CGColor(srgbRed: red, green: green, blue: blue, alpha: 1) }

    /// Hue, saturation and brightness, from 0 to 1.
    var hsb: (hue: Double, saturation: Double, brightness: Double) {
        let maxV = max(red, green, blue), minV = min(red, green, blue), delta = maxV - minV
        var hue = 0.0
        if delta > 0 {
            if maxV == red { hue = ((green - blue) / delta).truncatingRemainder(dividingBy: 6) }
            else if maxV == green { hue = (blue - red) / delta + 2 }
            else { hue = (red - green) / delta + 4 }
            hue /= 6
            if hue < 0 { hue += 1 }
        }
        return (hue, maxV == 0 ? 0 : delta / maxV, maxV)
    }

    init(hue: Double, saturation: Double, brightness: Double) {
        let h = (hue - floor(hue)) * 6, s = min(max(saturation, 0), 1), v = min(max(brightness, 0), 1)
        let c = v * s, x = c * (1 - abs(h.truncatingRemainder(dividingBy: 2) - 1)), m = v - c
        let (r, g, b): (Double, Double, Double) = switch Int(h) {
        case 0: (c, x, 0)
        case 1: (x, c, 0)
        case 2: (0, c, x)
        case 3: (0, x, c)
        case 4: (x, 0, c)
        default: (c, 0, x)
        }
        self.init(red: r + m, green: g + m, blue: b + m)
    }

    /// The same hue with another brightness, and at most `saturation`.
    func with(brightness: Double, maxSaturation: Double = 1) -> RGB {
        let hsb = hsb
        return RGB(hue: hsb.hue, saturation: min(hsb.saturation, maxSaturation), brightness: brightness)
    }
}

/// Two colors from the album art: `base`, the main color, and `accent`, a bright color for the
/// highlight. The solid and gradient backgrounds use them.
struct ArtPalette: Equatable, Hashable, Sendable {
    var base: RGB
    var accent: RGB

    /// For art with no color, and for no art.
    static let neutral = ArtPalette(base: RGB(hex: 0x2F5D8A), accent: RGB(hex: 0xF2C14E))

    /// The solid background: the main color, dark.
    var solid: RGB { base.with(brightness: 0.3, maxSaturation: 0.75) }

    /// The gradient background, top to bottom: the main color, a darker one, then the accent, dark.
    var gradient: [RGB] {
        [base.with(brightness: 0.55, maxSaturation: 0.7), base.with(brightness: 0.16, maxSaturation: 0.7),
         accent.with(brightness: 0.36, maxSaturation: 0.7)]
    }

    /// Reads the art at 24 × 24 pixels. The main color is the hue with the most colored area.
    /// The accent is the hue with the most light, strong color.
    static func from(_ image: CGImage?) -> ArtPalette {
        guard let image else { return .neutral }
        let side = 24
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        guard let context = CGContext(data: &pixels, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return .neutral }
        context.interpolationQuality = .medium
        context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))

        let buckets = 12
        var baseWeight = [Double](repeating: 0, count: buckets), accentWeight = baseWeight
        var sums = [RGB](repeating: RGB(red: 0, green: 0, blue: 0), count: buckets), counts = [Double](repeating: 0, count: buckets)
        var colored = 0.0
        for i in stride(from: 0, to: pixels.count, by: 4) {
            let color = RGB(red: Double(pixels[i]) / 255, green: Double(pixels[i + 1]) / 255, blue: Double(pixels[i + 2]) / 255)
            let (hue, saturation, brightness) = color.hsb
            guard saturation > 0.18, brightness > 0.15 else { continue }
            colored += 1
            let bucket = min(buckets - 1, Int(hue * Double(buckets)))
            baseWeight[bucket] += saturation
            // Blue at full brightness still looks dark, so the accent uses the luma.
            accentWeight[bucket] += saturation * pow(color.luma, 3)
            sums[bucket].red += color.red
            sums[bucket].green += color.green
            sums[bucket].blue += color.blue
            counts[bucket] += 1
        }
        // Art that is almost all gray keeps the neutral colors.
        guard colored >= Double(side * side) * 0.04 else { return .neutral }
        func average(_ bucket: Int) -> RGB {
            let n = max(counts[bucket], 1)
            return RGB(red: sums[bucket].red / n, green: sums[bucket].green / n, blue: sums[bucket].blue / n)
        }
        let baseBucket = baseWeight.indices.max { baseWeight[$0] < baseWeight[$1] }!
        // A hue on at least 2 % of the art.
        let visible = accentWeight.indices.filter { counts[$0] >= Double(side * side) * 0.02 }
        let accentBucket = visible.max { accentWeight[$0] < accentWeight[$1] } ?? baseBucket
        let accent = average(accentBucket).hsb
        return ArtPalette(base: average(baseBucket),
                          accent: RGB(hue: accent.hue, saturation: max(accent.saturation, 0.5), brightness: max(accent.brightness, 0.9)))
    }
}

extension NSImage {
    var cgImage: CGImage? { cgImage(forProposedRect: nil, context: nil, hints: nil) }
}
