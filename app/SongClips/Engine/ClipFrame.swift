import CoreText
import SwiftUI

// The picture of the clip video (issues #19 and #20). The Make screen shows this view as the
// preview, and ClipRenderer draws the same view into the video frames. The default style is the
// layout of `render_frame` in songclip.py. All sizes are in pixels of the finished video.

/// What the frame shows: the album art, the image of the user, the artist and the song title.
/// The colors of the images are read one time, here.
struct ClipContent {
    var art: PlatformImage?
    var artist: String
    var title: String
    var palette: ArtPalette
    /// The image file of the user (`ClipStyle.ownImage`), when the style has one.
    var ownImage: PlatformImage?
    var ownPalette: ArtPalette?
    /// The lyric lines of the clip, with times from the start of the clip (issue #26).
    var lyrics: [TimedLyric]

    init(art: PlatformImage?, artist: String, title: String, ownImage: PlatformImage? = nil, lyrics: [TimedLyric] = []) {
        self.art = art
        self.artist = artist
        self.title = title
        self.lyrics = lyrics
        palette = ArtPalette.from(art?.cgImage)
        self.ownImage = ownImage
        ownPalette = ownImage.map { ArtPalette.from($0.cgImage) }
    }

    /// The image in the art place: the image of the user when the style uses it as the cover.
    func cover(for style: ClipStyle) -> PlatformImage? {
        style.usesOwnCover ? ownImage ?? art : art
    }

    /// The colors of the image in the art place.
    func palette(for style: ClipStyle) -> ArtPalette {
        style.usesOwnCover ? ownPalette ?? palette : palette
    }

    /// A time that shows the lyrics well in a still preview: a part into the first line that is sung
    /// in the clip. 0 when the clip has no lyrics.
    func lyricsPreviewTime(length: Double) -> Double {
        guard let line = lyrics.first(where: { $0.overlaps(0, length) && $0.sungEnd > 0 }) else { return 0 }
        let start = max(0, line.start)
        return min(start + (line.sungEnd - start) * 0.55, length)
    }
}

/// The places of the parts of the frame, for one style.
struct FrameGeometry: Equatable {
    var width: CGFloat
    var height: CGFloat
    /// The album art (blurred cover), the record (vinyl) or the large art (full-bleed). Nil for
    /// type only.
    var art: CGRect?
    /// The left side of the text box and its width.
    var textLeft: CGFloat
    var textWidth: CGFloat
    var textAlignment: HorizontalAlignment
    /// The top of the letters of the title line.
    var titleTop: CGFloat
    var titleSize: CGFloat
    var artistSize: CGFloat
    /// From the bottom of the title font to the top of the artist line.
    var artistGap: CGFloat = 24
    /// The edge where full-bleed art fades into the background. Nil when the art fills the frame.
    var fadeEdge: Edge?
    /// The area of the lyrics (issue #26), under the artist line or above the title line.
    var lyrics: CGRect = .zero
    /// The largest font size of the lyrics.
    var lyricsSize: CGFloat = 0

    /// The progress bar along the bottom.
    var bar: CGRect { CGRect(x: 0, y: height - 10, width: width, height: 10) }

    init(_ style: ClipStyle) {
        let format = style.format
        width = CGFloat(format.size.width)
        height = CGFloat(format.size.height)
        textLeft = 70
        textWidth = width - 140
        textAlignment = .center
        titleTop = 0
        titleSize = 0
        artistSize = 0
        switch style.layout {
        case .blurredCover, .vinyl: setCentered(format, artSize: style.artSize)
        case .fullBleed: setFullBleed(format)
        case .typeOnly: setTypeOnly(format)
        }
        setLyrics(style)
    }

    /// The bottom of the artist line, for the largest font sizes.
    var artistBottom: CGFloat { titleTop + titleSize + artistGap + artistSize }

    /// The lyrics go in the free space next to the title and the artist. They do not cover them.
    private mutating func setLyrics(_ style: ClipStyle) {
        let format = style.format
        lyricsSize = switch format {
        case .vertical: 64
        case .portrait: 56
        case .square: 48
        case .landscape: 56
        }
        // Reels and TikTok put their buttons and the caption over the bottom of a vertical video.
        let bottomLimit = height - (format == .vertical ? 240 : 40)
        var top: CGFloat, bottom: CGFloat
        switch (style.layout, format) {
        case (.fullBleed, .vertical), (.fullBleed, .portrait), (.fullBleed, .square):
            // The text is at the bottom, so the lyrics go above the title.
            bottom = titleTop - 40
            top = bottom - (format == .vertical ? 260 : 180)
        case (.typeOnly, _):
            top = artistBottom + 70
            bottom = min(bottomLimit, top + (format == .vertical ? 360 : 240))
        case (_, .landscape):
            top = artistBottom + 50
            bottom = min(bottomLimit, top + 240)
        default:
            top = artistBottom + 44
            bottom = bottomLimit
        }
        // Keep space for one line of the minimum size.
        if bottom - top < 70 { bottom = min(height - 16, top + 70) }
        lyrics = CGRect(x: textLeft, y: top, width: textWidth, height: max(0, bottom - top))
    }

    /// The art in the middle, the text under it. The medium size of 9:16 and 1:1 is the layout of
    /// the old scripts. In 16:9 the text is at the right of the art.
    private mutating func setCentered(_ format: ClipFormat, artSize size: ClipStyle.ArtSize) {
        var medium: CGFloat = 0, mediumTop: CGFloat = 0, titleGap: CGFloat = 0
        switch format {
        case .vertical: (medium, mediumTop, titleSize, artistSize, titleGap) = (860, ((height - 860) / 2).rounded(.down) - 140, 78, 54, 70)
        case .portrait: (medium, mediumTop, titleSize, artistSize, titleGap) = (700, 223, 70, 50, 60)
        case .square: (medium, mediumTop, titleSize, artistSize, titleGap) = (620, 110, 60, 42, 50)
        case .landscape:
            titleSize = 84
            artistSize = 58
            let side = (680 * size.factor).rounded()
            art = CGRect(x: (500 - side / 2).rounded(.down), y: ((height - side) / 2).rounded(.down), width: side, height: side)
            textLeft = 920
            textWidth = width - 920 - 140
            textAlignment = .leading
            titleTop = ((height - (titleSize + artistGap + artistSize)) / 2).rounded(.down)
            return
        }
        let side = (medium * size.factor).rounded()
        let top = mediumTop + ((medium - side) / 2).rounded(.down)
        art = CGRect(x: ((width - side) / 2).rounded(.down), y: top, width: side, height: side)
        titleTop = top + side + titleGap
    }

    /// The art across the top (or the left side in 16:9), the text at the bottom left.
    private mutating func setFullBleed(_ format: ClipFormat) {
        textAlignment = .leading
        switch format {
        case .landscape:
            art = CGRect(x: 0, y: 0, width: height, height: height)
            fadeEdge = .trailing
            (titleSize, artistSize) = (84, 58)
            textLeft = height + 80
            textWidth = width - textLeft - 90
            titleTop = ((height - (titleSize + artistGap + artistSize)) / 2).rounded(.down)
        case .vertical, .portrait, .square:
            art = CGRect(x: 0, y: 0, width: width, height: width)
            fadeEdge = height - width >= 200 ? .bottom : nil
            (titleSize, artistSize) = format == .vertical ? (84, 58) : (72, 50)
            // Reels and TikTok put their buttons and the caption over the bottom of the video.
            let bottom: CGFloat = format == .vertical ? 260 : 80
            titleTop = height - bottom - (titleSize + artistGap + artistSize)
        }
    }

    /// No art: large text in the middle.
    private mutating func setTypeOnly(_ format: ClipFormat) {
        switch format {
        case .vertical: (titleSize, artistSize) = (132, 70)
        case .portrait: (titleSize, artistSize) = (120, 64)
        case .square: (titleSize, artistSize) = (104, 56)
        case .landscape: (titleSize, artistSize) = (142, 76)
        }
        artistGap = 36
        if format == .landscape {
            textLeft = 140
            textWidth = width - 280
        }
        titleTop = ((height - (titleSize + artistGap + artistSize)) / 2).rounded(.down)
    }
}

/// One frame of a clip video.
struct ClipFrameView: View {
    /// The parts to draw. The renderer draws the record and the progress bar itself, so they can
    /// move in each frame.
    enum Parts {
        /// All the parts, for the screens.
        case all
        /// All the parts that do not move.
        case still
    }

    var content: ClipContent
    var style: ClipStyle
    var parts: Parts = .all
    /// The turns of the record from the start, for the vinyl layout.
    var turn: Double = 0
    /// The part of the clip that played, from 0 to 1.
    var progress: Double = 0
    /// The seconds from the start of the clip, for the lyrics.
    var time: Double = 0

    var body: some View {
        let geometry = FrameGeometry(style)
        let titleText = FittedText.fit(content.title, font: .title, in: style.font, width: geometry.textWidth,
                                       start: geometry.titleSize)
        let artistText = FittedText.fit(content.artist, font: .artist, in: style.font, width: geometry.textWidth,
                                        start: geometry.artistSize)

        ZStack(alignment: .topLeading) {
            background(geometry)
            if let rect = geometry.art { art(in: rect, geometry: geometry) }
            // As in Pillow (anchor "mt"), the top of the letters of each line is at its top. The
            // artist line starts the size of the title font plus a gap below the title line.
            let artistTop = geometry.titleTop + titleText.font.pointSize + geometry.artistGap
            line(titleText, color: .white, top: geometry.titleTop, geometry: geometry)
            line(artistText, color: Color(white: 225 / 255), top: artistTop, geometry: geometry)
            if parts == .all, let layer = ClipFrame.lyricsLayer(content, style: style, geometry: geometry),
               let image = layer.image(at: time) {
                Image(decorative: image, scale: 1)
                    .offset(x: layer.rect.minX, y: layer.rect.minY)
            }
            if parts == .all && style.progressBar {
                let bar = geometry.bar
                Rectangle()
                    .fill(Color(platformColor: style.highlight.color(in: content.palette(for: style)).platformColor))
                    .frame(width: bar.width * min(max(progress, 0), 1), height: bar.height)
                    .offset(x: bar.minX, y: bar.minY)
            }
        }
        .frame(width: geometry.width, height: geometry.height, alignment: .topLeading)
        .clipped()
        .environment(\.colorScheme, .dark)
    }

    @ViewBuilder private func art(in rect: CGRect, geometry: FrameGeometry) -> some View {
        switch style.layout {
        case .blurredCover:
            // A soft shadow under the art, 10 pixels right and 24 pixels down.
            Rectangle()
                .fill(.black.opacity(170 / 255))
                .frame(width: rect.width, height: rect.height)
                .blur(radius: 30)
                .offset(x: rect.minX + 10, y: rect.minY + 24)
            ClipArt(art: content.cover(for: style))
                .frame(width: rect.width, height: rect.height)
                .clipped()
                .offset(x: rect.minX, y: rect.minY)
        case .vinyl:
            Circle()
                .fill(.black.opacity(0.5))
                .frame(width: rect.width, height: rect.height)
                .blur(radius: 30)
                .offset(x: rect.minX, y: rect.minY + 24)
            if parts == .all {
                VinylDisc(art: content.cover(for: style), size: rect.width)
                    .rotationEffect(.degrees(turn * 360))
                    .offset(x: rect.minX, y: rect.minY)
                VinylSheen(size: rect.width)
                    .offset(x: rect.minX, y: rect.minY)
            }
        case .fullBleed:
            ClipArt(art: content.cover(for: style))
                .frame(width: rect.width, height: rect.height)
                .clipped()
                .mask(fadeMask(geometry.fadeEdge))
                .offset(x: rect.minX, y: rect.minY)
            if geometry.fadeEdge == nil {
                // The text is over the art, so the bottom of the art is darker. The lyrics are above
                // the title, so with lyrics the dark part starts higher.
                let lyrics = style.lyrics != .none && !content.lyrics.isEmpty
                LinearGradient(stops: [.init(color: .clear, location: lyrics ? 0.3 : 0.5),
                                       .init(color: .black.opacity(lyrics ? 0.8 : 0.7), location: 1)],
                               startPoint: .top, endPoint: .bottom)
                    .frame(width: rect.width, height: rect.height)
                    .offset(x: rect.minX, y: rect.minY)
            }
        case .typeOnly:
            EmptyView()
        }
    }

    private func fadeMask(_ edge: Edge?) -> LinearGradient {
        let stops: [Gradient.Stop] = [.init(color: .black, location: 0.62), .init(color: .clear, location: 1)]
        return switch edge {
        case .bottom: LinearGradient(stops: stops, startPoint: .top, endPoint: .bottom)
        case .trailing: LinearGradient(stops: stops, startPoint: .leading, endPoint: .trailing)
        default: LinearGradient(colors: [.black], startPoint: .top, endPoint: .bottom)
        }
    }

    /// One line of text with the top of its letters at `top`. The line box of a Text starts one
    /// font ascender above the baseline.
    private func line(_ text: FittedText, color: Color, top: CGFloat, geometry: FrameGeometry) -> some View {
        let alignment: Alignment = geometry.textAlignment == .leading ? .leading : .center
        return Text(text.text)
            .font(Font(text.font))
            .foregroundStyle(color)
            .lineLimit(1)
            .fixedSize()
            .frame(width: geometry.textWidth, alignment: alignment)
            .offset(x: geometry.textLeft, y: top + text.inkTop - text.font.ascender)
    }

    @ViewBuilder private func background(_ geometry: FrameGeometry) -> some View {
        let palette = content.palette(for: style)
        switch style.background {
        case .ownImage where style.usesOwnBackground && content.ownImage != nil:
            // The image of the user fills the frame, a little darker so the text is easy to read.
            ClipArt(art: content.ownImage)
                .frame(width: geometry.width, height: geometry.height)
                .clipped()
                .overlay(Color.black.opacity(0.35))
        case .blurredArt, .ownImage:
            // The art scaled to cover the frame and cut to the frame, then blurred and made
            // darker. The cut comes first, as in Pillow, so no color from outside comes in.
            // Without the image of the user, its background is the blurred art.
            let side = max(geometry.width, geometry.height)
            ClipArt(art: content.cover(for: style))
                .frame(width: side, height: side)
                .frame(width: geometry.width, height: geometry.height)
                .clipped()
                .blur(radius: 60, opaque: true)
                .overlay(Color.black.opacity(0.45))
        case .solid:
            Color(platformColor: palette.solid.platformColor)
                .frame(width: geometry.width, height: geometry.height)
        case .gradient:
            LinearGradient(colors: palette.gradient.map { Color(platformColor: $0.platformColor) },
                           startPoint: UnitPoint(x: 0.37, y: 0), endPoint: UnitPoint(x: 0.63, y: 1))
                .frame(width: geometry.width, height: geometry.height)
        }
    }
}

/// The art as a square from the center of the image. Without art, a dark gray square.
struct ClipArt: View {
    var art: PlatformImage?

    var body: some View {
        if let art {
            Image(platformImage: art)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fill)
        } else {
            Rectangle().fill(Color(white: 0.2))
        }
    }
}

/// A black record with grooves. The album art is its label.
struct VinylDisc: View {
    var art: PlatformImage?
    var size: CGFloat

    var body: some View {
        let label = (size * 0.4).rounded()
        ZStack {
            Canvas { context, canvas in
                let center = CGPoint(x: canvas.width / 2, y: canvas.height / 2)
                context.fill(Path(ellipseIn: CGRect(origin: .zero, size: canvas)), with: .color(Color(red: 17 / 255, green: 17 / 255, blue: 20 / 255)))
                var radius = canvas.width / 2 - 14
                while radius > label / 2 + 10 {
                    let ring = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
                    context.stroke(Path(ellipseIn: ring), with: .color(Color(red: 30 / 255, green: 30 / 255, blue: 36 / 255)), lineWidth: 2)
                    radius -= 7
                }
            }
            .frame(width: size, height: size)
            ClipArt(art: art)
                .frame(width: label, height: label)
                .clipShape(Circle())
            Circle()
                .fill(Color(red: 11 / 255, green: 11 / 255, blue: 13 / 255))
                .frame(width: (label * 0.14).rounded(), height: (label * 0.14).rounded())
        }
        .frame(width: size, height: size)
    }
}

/// Light on the record. It does not turn with the record.
struct VinylSheen: View {
    var size: CGFloat

    var body: some View {
        let light = Color.white.opacity(0.09)
        AngularGradient(colors: [.clear, light, .clear, .clear, .clear, light, .clear, .clear], center: .center,
                        angle: .degrees(-20))
            .frame(width: size, height: size)
            .clipShape(Circle())
            .mask {
                // Only on the grooves, not on the label.
                Circle().fill(.black).overlay(Circle().fill(.black).frame(width: size * 0.42).blendMode(.destinationOut))
                    .compositingGroup()
            }
    }
}

/// Text that fits a width: a smaller font, then "…" at the end. The same steps as `fit_text` in
/// songclip.py.
struct FittedText: Equatable {
    enum Face {
        case title, artist

        func font(size: CGFloat, in choice: ClipStyle.FontChoice = .sans) -> PlatformFont {
            choice.font(bold: self == .title, size: size)
        }
    }

    var text: String
    var font: PlatformFont

    static let minimumSize: CGFloat = 28

    /// The height of the letters above the baseline, for this text in this font.
    var inkTop: CGFloat {
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: font]))
        return CTLineGetBoundsWithOptions(line, .useGlyphPathBounds).maxY
    }

    static func width(_ text: String, _ font: PlatformFont) -> CGFloat {
        (text as NSString).size(withAttributes: [.font: font]).width
    }

    /// Makes the font 2 pixels smaller each time until the text fits. At the minimum size, it
    /// removes letters from the end and adds "…".
    static func fit(_ text: String, font face: Face, in choice: ClipStyle.FontChoice = .sans,
                    width: CGFloat, start: CGFloat) -> FittedText {
        var size = start
        while size > minimumSize {
            let font = face.font(size: size, in: choice)
            if Self.width(text, font) <= width { return FittedText(text: text, font: font) }
            size -= 2
        }
        let font = face.font(size: minimumSize, in: choice)
        var cut = text
        while !cut.isEmpty && Self.width(cut + "…", font) > width { cut.removeLast() }
        return FittedText(text: cut.trimmingCharacters(in: .whitespaces) + "…", font: font)
    }
}

enum ClipFrame {
    /// One turn of the record takes this many seconds.
    static let secondsPerTurn = 5.0

    /// Draws a view at its full size, one point to one pixel.
    @MainActor static func image(of view: some View, width: CGFloat, height: CGFloat, opaque: Bool) -> CGImage? {
        let renderer = ImageRenderer(content: view)
        renderer.scale = 1
        renderer.proposedSize = ProposedViewSize(width: width, height: height)
        renderer.isOpaque = opaque
        return renderer.cgImage
    }

    /// Draws the whole frame at the start of the clip.
    @MainActor static func image(_ content: ClipContent, style: ClipStyle) -> CGImage? {
        let geometry = FrameGeometry(style)
        return image(of: ClipFrameView(content: content, style: style), width: geometry.width, height: geometry.height, opaque: true)
    }

    /// The parts of the video for the renderer: the still part, and the parts that move.
    @MainActor static func scene(_ content: ClipContent, style: ClipStyle) -> ClipRenderer.Scene? {
        let geometry = FrameGeometry(style)
        guard let still = image(of: ClipFrameView(content: content, style: style, parts: .still),
                                width: geometry.width, height: geometry.height, opaque: true) else { return nil }
        var scene = ClipRenderer.Scene(still: still)
        if style.layout == .vinyl, let rect = geometry.art {
            guard let disc = image(of: VinylDisc(art: content.cover(for: style), size: rect.width), width: rect.width, height: rect.height, opaque: false),
                  let sheen = image(of: VinylSheen(size: rect.width), width: rect.width, height: rect.height, opaque: false)
            else { return nil }
            scene.record = ClipRenderer.Scene.Record(disc: disc, sheen: sheen, rect: rect, secondsPerTurn: secondsPerTurn)
        }
        if style.progressBar {
            scene.bar = ClipRenderer.Scene.Bar(rect: geometry.bar, color: style.highlight.color(in: content.palette(for: style)).cgColor)
        }
        scene.lyrics = lyricsLayer(content, style: style, geometry: geometry)
        return scene
    }

    /// The lyrics of the clip in the style. Nil when the style shows no lyrics or the clip has none.
    static func lyricsLayer(_ content: ClipContent, style: ClipStyle, geometry: FrameGeometry? = nil) -> LyricsLayer? {
        guard style.lyrics != .none, !content.lyrics.isEmpty else { return nil }
        let geometry = geometry ?? FrameGeometry(style)
        return LyricsLayer(lines: content.lyrics, style: style.lyrics, font: style.font,
                           highlight: style.highlight.color(in: content.palette(for: style)),
                           rect: geometry.lyrics, size: geometry.lyricsSize, centered: geometry.textAlignment != .leading)
    }
}

/// The frame at a small size, for the screens. It is the same view as in the video. When
/// `playing` is true, the record turns and the progress bar grows, as in the video.
struct ClipFramePreview: View {
    var content: ClipContent
    var style: ClipStyle
    /// The height on the screen, in points.
    var height: CGFloat
    var playing = false
    /// The length of the clip, for the progress bar.
    var seconds: Double = 15
    /// The time in the clip from the audio that plays (issue #70). Nil: the preview uses its own clock.
    var clock: Double? = nil

    @State private var start = Date()
    /// With Reduce Motion, the vinyl does not turn in the preview. The video still turns.
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let geometry = FrameGeometry(style)
        let scale = height / geometry.height
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !playing || clock != nil)) { timeline in
            let moving = playing || clock != nil
            let time = clock ?? (playing ? timeline.date.timeIntervalSince(start).truncatingRemainder(dividingBy: max(seconds, 1)) : 0)
            ClipFrameView(content: content, style: style, turn: reduceMotion ? 0 : time / ClipFrame.secondsPerTurn,
                          progress: moving ? time / max(seconds, 1) : 0.35,
                          time: moving ? time : content.lyricsPreviewTime(length: seconds))
                .scaleEffect(scale, anchor: .topLeading)
                .frame(width: geometry.width * scale, height: height, alignment: .topLeading)
        }
        .frame(width: geometry.width * scale, height: height)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .shadow(color: .black.opacity(0.2), radius: 6, y: 2)
        .onChange(of: playing) { if playing { start = Date() } }
        .accessibilityElement()
        .accessibilityLabel("Preview of the video: \(content.title) by \(content.artist), \(style.layout.label), \(style.format.label)")
    }
}
