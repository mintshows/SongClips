import AppKit
import CoreText
import SwiftUI

// The picture of the clip video (issue #19). The Make screen shows this view as the preview,
// and ClipRenderer draws the same view into each video frame. The layout is the one of
// `render_frame` in songclip.py. All sizes are in pixels of the finished video.

/// One frame of a clip video: the album art over a blurred copy of itself, with the song title
/// and the artist under it.
struct ClipFrameView: View {
    var art: NSImage?
    var artist: String
    var title: String
    var format: ClipFormat

    /// The sizes of the layout for one format.
    struct Layout {
        var width: CGFloat
        var height: CGFloat
        var artSize: CGFloat
        var artTop: CGFloat
        var titleSize: CGFloat
        var artistSize: CGFloat
        /// From the bottom of the art to the top of the title.
        var titleGap: CGFloat

        init(_ format: ClipFormat) {
            let size = format.size
            width = CGFloat(size.width)
            height = CGFloat(size.height)
            let square = format == .square
            artSize = square ? 620 : 860
            artTop = square ? 110 : ((height - artSize) / 2).rounded(.down) - 140
            titleSize = square ? 60 : 78
            artistSize = square ? 42 : 54
            titleGap = square ? 50 : 70
        }

        /// The text can use the width less 70 pixels on each side.
        var textWidth: CGFloat { width - 140 }
    }

    var body: some View {
        let layout = Layout(format)
        let titleText = FittedText.fit(title, font: .title, width: layout.textWidth, start: layout.titleSize)
        let artistText = FittedText.fit(artist, font: .artist, width: layout.textWidth, start: layout.artistSize)
        let artLeft = ((layout.width - layout.artSize) / 2).rounded(.down)

        ZStack(alignment: .topLeading) {
            background(layout)
            // A soft shadow under the art, 10 pixels right and 24 pixels down.
            Rectangle()
                .fill(.black.opacity(170 / 255))
                .frame(width: layout.artSize, height: layout.artSize)
                .blur(radius: 30)
                .offset(x: artLeft + 10, y: layout.artTop + 24)
            artImage
                .frame(width: layout.artSize, height: layout.artSize)
                .clipped()
                .offset(x: artLeft, y: layout.artTop)
            // As in Pillow (anchor "mt"), the top of the letters of each line is at its top. The
            // artist line starts the size of the title font plus 24 pixels below the title line.
            let titleTop = layout.artTop + layout.artSize + layout.titleGap
            let artistTop = titleTop + titleText.font.pointSize + 24
            line(titleText, color: .white, top: titleTop, width: layout.width)
            line(artistText, color: Color(white: 225 / 255), top: artistTop, width: layout.width)
        }
        .frame(width: layout.width, height: layout.height, alignment: .topLeading)
        .clipped()
        .environment(\.colorScheme, .dark)
    }

    /// One line of text, centered, with the top of its letters at `top`. The line box of a Text
    /// starts one font ascender above the baseline.
    private func line(_ text: FittedText, color: Color, top: CGFloat, width: CGFloat) -> some View {
        Text(text.text)
            .font(Font(text.font))
            .foregroundStyle(color)
            .lineLimit(1)
            .fixedSize()
            .frame(width: width)
            .offset(y: top + text.inkTop - text.font.ascender)
    }

    /// The art scaled to cover the frame and cut to the frame, then blurred and made darker.
    /// The cut comes first, as in Pillow, so no color from outside the frame comes in.
    private func background(_ layout: Layout) -> some View {
        let side = max(layout.width, layout.height)
        return artImage
            .frame(width: side, height: side)
            .frame(width: layout.width, height: layout.height)
            .clipped()
            .blur(radius: 60, opaque: true)
            .overlay(Color.black.opacity(0.45))
    }

    /// The art as a square from the center of the image. Without art, a dark gray square.
    @ViewBuilder private var artImage: some View {
        if let art {
            Image(nsImage: art)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fill)
        } else {
            Rectangle().fill(Color(white: 0.2))
        }
    }
}

/// Text that fits a width: a smaller font, then "…" at the end. The same steps as `fit_text` in
/// songclip.py.
struct FittedText: Equatable {
    enum Face {
        case title, artist

        func font(size: CGFloat) -> NSFont {
            let name = self == .title ? "AvenirNext-Bold" : "AvenirNext-Medium"
            return NSFont(name: name, size: size) ?? NSFont(name: "Helvetica", size: size) ?? .systemFont(ofSize: size)
        }
    }

    var text: String
    var font: NSFont

    static let minimumSize: CGFloat = 28

    /// The height of the letters above the baseline, for this text in this font.
    var inkTop: CGFloat {
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: font]))
        return CTLineGetBoundsWithOptions(line, .useGlyphPathBounds).maxY
    }

    static func width(_ text: String, _ font: NSFont) -> CGFloat {
        (text as NSString).size(withAttributes: [.font: font]).width
    }

    /// Makes the font 2 pixels smaller each time until the text fits. At the minimum size, it
    /// removes letters from the end and adds "…".
    static func fit(_ text: String, font face: Face, width: CGFloat, start: CGFloat) -> FittedText {
        var size = start
        while size > minimumSize {
            let font = face.font(size: size)
            if Self.width(text, font) <= width { return FittedText(text: text, font: font) }
            size -= 2
        }
        let font = face.font(size: minimumSize)
        var cut = text
        while !cut.isEmpty && Self.width(cut + "…", font) > width { cut.removeLast() }
        return FittedText(text: cut.trimmingCharacters(in: .whitespaces) + "…", font: font)
    }
}

enum ClipFrame {
    /// Draws the frame at the full size of the format, one point to one pixel.
    @MainActor static func image(art: NSImage?, artist: String, title: String, format: ClipFormat) -> CGImage? {
        let layout = ClipFrameView.Layout(format)
        let renderer = ImageRenderer(content: ClipFrameView(art: art, artist: artist, title: title, format: format))
        renderer.scale = 1
        renderer.proposedSize = ProposedViewSize(width: layout.width, height: layout.height)
        renderer.isOpaque = true
        return renderer.cgImage
    }
}

/// The frame at a small size, for the screens. It is the same view as in the video.
struct ClipFramePreview: View {
    var art: NSImage?
    var artist: String
    var title: String
    var format: ClipFormat
    /// The height on the screen, in points.
    var height: CGFloat

    var body: some View {
        let layout = ClipFrameView.Layout(format)
        let scale = height / layout.height
        ClipFrameView(art: art, artist: artist, title: title, format: format)
            .scaleEffect(scale, anchor: .topLeading)
            .frame(width: layout.width * scale, height: height, alignment: .topLeading)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .shadow(color: .black.opacity(0.2), radius: 6, y: 2)
            .accessibilityElement()
            .accessibilityLabel("Preview of the video: \(title) by \(artist)")
    }
}
