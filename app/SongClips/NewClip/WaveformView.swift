import SwiftUI

/// The song waveform with the clip window. Drag the window to move it, or click to start the clip there.
struct WaveformView: View {
    var waveform: Waveform
    var start: Double
    var length: Double
    var playhead: Double?
    /// Moves the clip for a drag or a click. `onDragEnd` follows, so one drag is one undo action.
    var onDrag: (Double) -> Void
    var onDragEnd: () -> Void
    /// Moves the clip in one step, for VoiceOver.
    var onSetStart: (Double) -> Void

    /// Seconds between the pointer and the clip start, fixed when a drag begins.
    @State private var dragOffset: Double?
    /// True while the pointer is over the clip window.
    @State private var overWindow = false
    @Environment(\.colorScheme) private var colorScheme

    /// The size of the grips on the top and bottom edges of the clip window.
    nonisolated static let gripSize = CGSize(width: 28, height: 6)

    /// The help tag. The length comes from the length picker, so a drag only moves the clip.
    nonisolated static let helpText = "Drag to move the clip. Click the waveform to start the clip there."

    /// True when the clip window is wide enough for the grips, with some space at each side.
    nonisolated static func showsGrips(windowWidth: CGFloat) -> Bool { windowWidth >= gripSize.width + 12 }

    /// The opacity of the bars outside the clip. Light mode needs more, so the song stays visible.
    nonisolated static func neutralOpacity(_ scheme: ColorScheme) -> Double { scheme == .light ? 0.8 : 0.55 }

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let height = geo.size.height
            let total = max(waveform.duration, 0.001)
            let x = { (t: Double) in CGFloat(t / total) * width }

            ZStack(alignment: .topLeading) {
                Canvas { context, size in draw(in: &context, size: size) }

                RoundedRectangle(cornerRadius: 6)
                    // The clip window is a selection, so it has the accent color of the user (#74).
                    .fill(Color.accentColor.opacity(0.08))
                    .strokeBorder(Color.accentColor, lineWidth: 2)
                    .frame(width: max(4, x(length)), height: height)
                    .offset(x: x(start))
                    .allowsHitTesting(false)

                // Grips on the top and bottom edges of the clip window show that the window moves.
                if Self.showsGrips(windowWidth: x(length)) {
                    let grip = Self.gripSize
                    let gripX = x(start) + x(length) / 2 - grip.width / 2
                    ForEach([-2, height - grip.height + 2], id: \.self) { y in
                        Capsule()
                            .fill(Color.accentColor)
                            .frame(width: grip.width, height: grip.height)
                            .overlay(Capsule().strokeBorder(.background, lineWidth: 1))
                            .offset(x: gripX, y: y)
                    }
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }

                if let playhead {
                    Rectangle()
                        .fill(Color.primary)
                        .frame(width: 2, height: height)
                        .offset(x: x(playhead) - 1)
                        .allowsHitTesting(false)
                }
            }
            .contentShape(Rectangle())
            #if os(macOS)
            // An open hand over the clip window, a closed hand while it moves.
            .pointerStyle(dragOffset != nil ? .grabActive : overWindow ? .grabIdle : nil)
            .onContinuousHover { phase in
                if case .active(let point) = phase {
                    let time = Double(point.x / max(width, 1)) * total
                    overWindow = time >= start && time <= start + length
                } else {
                    overWindow = false
                }
            }
            #endif
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let began = Double(value.startLocation.x / width) * total
                        let now = Double(value.location.x / width) * total
                        if dragOffset == nil {
                            dragOffset = (began >= start && began <= start + length) ? began - start : 0
                        }
                        onDrag(now - (dragOffset ?? 0))
                    }
                    .onEnded { _ in
                        dragOffset = nil
                        onDragEnd()
                    }
            )
        }
        .accessibilityElement()
        .accessibilityLabel("Clip window")
        .accessibilityValue("\(formatTime(start)) to \(formatTime(start + length))")
        .accessibilityAdjustableAction { direction in
            onSetStart(start + (direction == .increment ? 1 : -1))
        }
    }

    private func draw(in context: inout GraphicsContext, size: CGSize) {
        let levels = waveform.levels
        guard !levels.isEmpty, waveform.duration > 0 else { return }
        let barCount = max(1, min(levels.count, Int(size.width / 3)))
        let barWidth = size.width / CGFloat(barCount)
        let binsPerBar = Double(levels.count) / Double(barCount)

        for i in 0..<barCount {
            let lo = Int(Double(i) * binsPerBar)
            let hi = min(levels.count, max(lo + 1, Int(Double(i + 1) * binsPerBar)))
            // Squared, so quiet and loud parts look more different. Mastered songs have little range.
            let level = CGFloat(pow(levels[lo..<hi].max() ?? 0, 2))
            let barHeight = max(2, level * size.height * 0.92)
            let time = (Double(i) + 0.5) / Double(barCount) * waveform.duration
            let inWindow = time >= start && time < start + length
            let played = playhead.map { inWindow && time <= $0 } ?? false
            let color: Color = played ? .primary : inWindow ? .accentColor
                : .secondary.opacity(Self.neutralOpacity(colorScheme))
            let rect = CGRect(x: CGFloat(i) * barWidth, y: (size.height - barHeight) / 2,
                              width: max(1, barWidth - 1), height: barHeight)
            context.fill(Path(roundedRect: rect, cornerRadius: 1), with: .color(color))
        }
    }
}
