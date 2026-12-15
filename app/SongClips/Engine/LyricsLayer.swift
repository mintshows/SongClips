import SwiftUI
import CoreText

/// Draws the lyrics of a clip at one time (issue #26). The video renderer calls it for each frame,
/// and the preview on the screens draws the same image, so the preview is the same as the video.
/// It uses Core Text, so it works outside the main thread.
struct LyricsLayer: Sendable {
    /// The lines, with times from the start of the clip.
    var lines: [TimedLyric]
    var style: ClipStyle.LyricStyle
    var font: ClipStyle.FontChoice
    var highlight: RGB
    /// The area of the lyrics, in pixels from the top left of the frame.
    var rect: CGRect
    /// The largest font size. A long line gets a smaller font.
    var size: CGFloat
    var centered: Bool

    /// A line fades in and out in this time.
    static let fadeSeconds = 0.15
    /// A line stays this long after its last word, when no line comes before that. In LRC a line
    /// lasts until the next line, also through a long instrumental part.
    static let holdSeconds = 4.0
    static let minimumSize: CGFloat = 28

    /// The line that shows at `seconds`. Nil in a pause.
    func lineIndex(at seconds: Double) -> Int? {
        lines.lastIndex { $0.start <= seconds && seconds < Self.visibleEnd(of: $0) }
    }

    /// The time when the line goes away.
    static func visibleEnd(of line: TimedLyric) -> Double {
        min(line.end, line.sungEnd + holdSeconds)
    }

    /// From 0 to 1: the line fades in at its start, and fades out at its end when no line comes
    /// right after it.
    func opacity(of index: Int, at seconds: Double) -> Double {
        guard style != .wordByWord else { return 1 }
        let line = lines[index]
        let end = Self.visibleEnd(of: line)
        var value = min(1, max(0, (seconds - line.start) / Self.fadeSeconds))
        let next = index + 1 < lines.count ? lines[index + 1].start : nil
        if next.map({ $0 - end > 0.05 }) ?? true {
            value = min(value, max(0, (end - seconds) / Self.fadeSeconds))
        }
        return value
    }

    // MARK: Drawing

    /// Draws the lyrics into a context of a frame that is `frameHeight` pixels high. The context
    /// counts y from the bottom.
    func draw(in context: CGContext, at seconds: Double, frameHeight: CGFloat) {
        guard style != .none, let index = lineIndex(at: seconds) else { return }
        let alpha = opacity(of: index, at: seconds)
        guard alpha > 0 else { return }
        // The area with y from the bottom.
        let box = CGRect(x: rect.minX, y: frameHeight - rect.maxY, width: rect.width, height: rect.height)

        context.saveGState()
        defer { context.restoreGState() }
        context.setAlpha(alpha)
        context.textMatrix = .identity

        let text = fitted { attributedText(index: index, at: seconds, size: $0) }
        if style == .subtitleBar {
            let pad = (text.size * 0.4).rounded()
            let width = min(box.width, text.bounds.width + pad * 2)
            let height = text.bounds.height + pad * 1.2
            let x = centered ? box.midX - width / 2 : box.minX
            let bar = CGRect(x: x, y: box.midY - height / 2, width: width, height: height)
            context.setFillColor(CGColor(gray: 0, alpha: 0.62))
            context.addPath(CGPath(roundedRect: bar, cornerWidth: pad * 0.6, cornerHeight: pad * 0.6, transform: nil))
            context.fillPath()
            draw(text, in: bar.insetBy(dx: pad, dy: 0), context: context)
        } else {
            // A soft shadow keeps the text easy to read over the art.
            context.setShadow(offset: CGSize(width: 0, height: -3), blur: 14, color: CGColor(gray: 0, alpha: 0.65))
            draw(text, in: box, context: context)
        }
    }

    /// The lyrics at `seconds` as an image of the lyrics area, for the screens.
    func image(at seconds: Double) -> CGImage? {
        let width = Int(rect.width.rounded(.up)), height = Int(rect.height.rounded(.up))
        guard width > 0, height > 0,
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        var local = self
        local.rect.origin = .zero
        local.draw(in: context, at: seconds, frameHeight: CGFloat(height))
        return context.makeImage()
    }

    // MARK: Text

    private struct Fitted {
        var string: NSAttributedString
        var size: CGFloat
        var bounds: CGSize
    }

    /// The text at the largest size that fits the area, 4 pixels smaller each time.
    private func fitted(_ build: (CGFloat) -> NSAttributedString) -> Fitted {
        let scale: CGFloat = switch style {
        case .wordByWord: 1.5
        case .subtitleBar: 0.8
        default: 1
        }
        var size = (self.size * scale).rounded()
        while true {
            let string = build(size)
            let framesetter = CTFramesetterCreateWithAttributedString(string)
            let pad = style == .subtitleBar ? (size * 0.4).rounded() : 0
            let suggested = CTFramesetterSuggestFrameSizeWithConstraints(
                framesetter, CFRange(), nil, CGSize(width: rect.width - pad * 2, height: .greatestFiniteMagnitude), nil)
            if suggested.height + pad * 1.2 <= rect.height || size <= Self.minimumSize {
                return Fitted(string: string, size: size, bounds: CGSize(width: suggested.width.rounded(.up), height: suggested.height.rounded(.up)))
            }
            size = max(Self.minimumSize, size - 4)
        }
    }

    /// Draws the text in the middle of `box`, from the top of its first line.
    private func draw(_ text: Fitted, in box: CGRect, context: CGContext) {
        let framesetter = CTFramesetterCreateWithAttributedString(text.string)
        let height = text.bounds.height + 2
        let frameRect = CGRect(x: box.minX, y: box.midY - height / 2, width: box.width, height: height)
        let frame = CTFramesetterCreateFrame(framesetter, CFRange(), CGPath(rect: frameRect, transform: nil), nil)
        CTFrameDraw(frame, context)
    }

    private func attributedText(index: Int, at seconds: Double, size: CGFloat) -> NSAttributedString {
        let line = lines[index]
        let white = CGColor(gray: 1, alpha: 1)
        let accent = highlight.cgColor
        let bold = font.font(bold: style != .subtitleBar, size: size)
        let text = NSMutableAttributedString(string: line.text, attributes: attributes(bold, white))

        switch style {
        case .none, .line, .subtitleBar:
            break
        case .karaoke:
            // The words that are not sung yet are gray. Each word takes the highlight color when it is sung.
            text.addAttribute(Self.colorKey, value: CGColor(gray: 1, alpha: 0.5), range: NSRange(location: 0, length: text.length))
            for word in line.words where word.start <= seconds {
                text.addAttribute(Self.colorKey, value: accent, range: word.range)
            }
            if index + 1 < lines.count, lines[index + 1].start - line.end < 8 {
                let next = NSAttributedString(string: "\n" + lines[index + 1].text,
                                              attributes: attributes(font.font(bold: true, size: (size * 0.72).rounded()),
                                                                     CGColor(gray: 1, alpha: 0.4)))
                text.append(next)
            }
        case .typewriter:
            // The letters that are not typed yet are clear, so the typed letters do not move.
            let typed = typedLength(of: line, at: seconds)
            if typed < text.length {
                text.addAttribute(Self.colorKey, value: CGColor(gray: 1, alpha: 0),
                                  range: NSRange(location: typed, length: text.length - typed))
            }
        case .wordByWord:
            let words = line.words
            guard let word = words.last(where: { $0.start <= seconds }) ?? words.first else { break }
            return NSAttributedString(string: (line.text as NSString).substring(with: word.range), attributes: attributes(bold, accent))
        }
        return text
    }

    /// The number of UTF-16 units that show at `seconds`, in the typewriter style.
    func typedLength(of line: TimedLyric, at seconds: Double) -> Int {
        let length = (line.text as NSString).length
        let sung = line.sungEnd
        guard sung > line.start else { return length }
        let part = min(1, max(0, (seconds - line.start) / (sung - line.start)))
        // Do not cut a letter that is more than one UTF-16 unit, such as an emoji.
        let raw = Int((Double(length) * part).rounded(.up))
        guard raw > 0 else { return 0 }
        return (line.text as NSString).rangeOfComposedCharacterSequences(for: NSRange(location: 0, length: raw)).length
    }

    private static let colorKey = NSAttributedString.Key(kCTForegroundColorAttributeName as String)

    private func attributes(_ font: PlatformFont, _ color: CGColor) -> [NSAttributedString.Key: Any] {
        var alignment: CTTextAlignment = centered ? .center : .left
        let paragraph = withUnsafeBytes(of: &alignment) { bytes in
            var setting = CTParagraphStyleSetting(spec: .alignment, valueSize: MemoryLayout<CTTextAlignment>.size,
                                                  value: bytes.baseAddress!)
            return CTParagraphStyleCreate(&setting, 1)
        }
        return [
            NSAttributedString.Key(kCTFontAttributeName as String): font as CTFont,
            Self.colorKey: color,
            NSAttributedString.Key(kCTParagraphStyleAttributeName as String): paragraph,
        ]
    }
}
