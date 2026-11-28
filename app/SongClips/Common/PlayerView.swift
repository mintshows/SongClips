import AVKit
import SwiftUI

/// An AppKit player view. The SwiftUI `VideoPlayer` stopped the app when it first appeared
/// (a crash in the AVKit SwiftUI overlay), so the app uses `AVPlayerView` directly.
struct PlayerView: NSViewRepresentable {
    var player: AVPlayer?
    /// False when `PlayerControls` show under the video. The inline controls then stay off.
    var showsControls = true

    func makeNSView(context: Context) -> AVPlayerView {
        let view = AVPlayerView()
        view.videoGravity = .resizeAspect
        view.showsFullScreenToggleButton = true
        view.controlsStyle = showsControls ? .inline : .none
        return view
    }

    func updateNSView(_ view: AVPlayerView, context: Context) {
        if view.player !== player { view.player = player }
        let style: AVPlayerViewControlsStyle = showsControls ? .inline : .none
        if view.controlsStyle != style { view.controlsStyle = style }
    }
}

/// Where the video is and how long it is. The player controls show it.
struct PlaybackPosition: Equatable {
    var seconds: Double
    var duration: Double

    /// A bad or unknown value becomes zero. The position stays inside the video.
    init(seconds: Double, duration: Double) {
        let duration = duration.isFinite && duration > 0 ? duration : 0
        let seconds = seconds.isFinite ? max(0, seconds) : 0
        self.duration = duration
        self.seconds = duration > 0 ? min(seconds, duration) : seconds
    }

    /// The scrubber range. It is never empty, so the slider always works.
    var range: ClosedRange<Double> { 0...max(duration, 0.1) }

    /// True at the end of the video. Play then starts again from the start.
    var isAtEnd: Bool { duration > 0 && seconds >= duration - 0.1 }

    /// The time from the start, in whole seconds: 12.7 -> "0:12".
    var elapsedText: String { formatTime(seconds.rounded(.down)) }

    var durationText: String { formatTime(duration) }
}

/// A play button, a scrubber and the time under a video. They stay on screen when the video
/// is paused, so the video does not look like a still picture.
struct PlayerControls: View {
    let player: AVPlayer
    /// The length to show until the video file gives its own length.
    var fallbackDuration: Double = 0

    @State private var position = PlaybackPosition(seconds: 0, duration: 0)
    @State private var isPlaying = false
    @State private var isScrubbing = false
    /// True when the video played before the scrub. It plays again after the scrub.
    @State private var playsAfterScrub = false

    var body: some View {
        HStack(spacing: 8) {
            // A standard bordered button, with the symbol in full strength.
            Button(action: togglePlay) {
                Label(isPlaying ? "Pause" : "Play", systemImage: isPlaying ? "pause.fill" : "play.fill")
                    .labelStyle(.iconOnly)
            }
            .buttonStyle(.bordered)
            .controlSize(.regular)
            .help(isPlaying ? "Pause" : "Play")
            .accessibilityLabel(isPlaying ? "Pause" : "Play")

            Text(position.elapsedText)
                .monospacedDigit()
                .foregroundStyle(.secondary)
            Scrubber(value: scrubPosition, range: position.range, onEditingChanged: scrub)
                .accessibilityLabel("Playback position")
                .accessibilityValue("\(position.elapsedText) of \(position.durationText)")
            Text(position.durationText)
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
        .font(.callout.monospacedDigit())
        .task(id: ObjectIdentifier(player)) {
            // The player gives no SwiftUI updates. A short poll keeps the time and the button correct.
            while !Task.isCancelled {
                refresh()
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
    }

    private var scrubPosition: Binding<Double> {
        Binding {
            position.seconds
        } set: { seconds in
            position.seconds = seconds
            player.seek(to: CMTime(seconds: seconds, preferredTimescale: 600),
                        toleranceBefore: .zero, toleranceAfter: .zero)
        }
    }

    private func togglePlay() {
        if isPlaying {
            player.pause()
        } else {
            if position.isAtEnd { player.seek(to: .zero) }
            player.play()
        }
        refresh()
    }

    private func scrub(_ editing: Bool) {
        if editing {
            playsAfterScrub = isPlaying
            isScrubbing = true
            player.pause()
        } else {
            isScrubbing = false
            if playsAfterScrub { player.play() }
        }
    }

    private func refresh() {
        let playing = player.timeControlStatus != .paused
        if playing != isPlaying { isPlaying = playing }
        guard !isScrubbing else { return }
        let itemDuration = player.currentItem?.duration.seconds ?? .nan
        let now = PlaybackPosition(seconds: player.currentTime().seconds,
                                   duration: itemDuration.isFinite && itemDuration > 0 ? itemDuration : fallbackDuration)
        if now != position { position = now }
    }
}

/// The scrubber of `PlayerControls`. The track of the native slider is faint under a video
/// (about 1.3:1), so this one draws the track in the secondary label color and the played part
/// in the accent color. Drag or click to move, or use the arrow keys and VoiceOver.
struct Scrubber: View {
    @Binding var value: Double
    var range: ClosedRange<Double>
    var onEditingChanged: (Bool) -> Void = { _ in }

    @State private var isDragging = false
    @Environment(\.isEnabled) private var isEnabled

    private let thumbSize: CGFloat = 14

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let x = Self.fraction(of: value, in: range) * max(width - thumbSize, 0)
            ZStack(alignment: .leading) {
                Capsule().fill(.secondary)
                    .frame(height: 4)
                    .padding(.horizontal, thumbSize / 2)
                Capsule().fill(.tint)
                    .frame(width: x, height: 4)
                    .padding(.leading, thumbSize / 2)
                Circle()
                    .fill(.white)
                    .overlay(Circle().strokeBorder(.secondary, lineWidth: 0.5))
                    .shadow(color: .black.opacity(0.25), radius: 1, y: 0.5)
                    .frame(width: thumbSize, height: thumbSize)
                    .offset(x: x)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { drag in
                    if !isDragging {
                        isDragging = true
                        onEditingChanged(true)
                    }
                    value = Self.value(atX: drag.location.x, width: width, thumbSize: thumbSize, range: range)
                }
                .onEnded { _ in
                    isDragging = false
                    onEditingChanged(false)
                })
        }
        .frame(height: thumbSize + 4)
        .opacity(isEnabled ? 1 : 0.5)
        .focusable(interactions: .activate)
        .onKeyPress(keys: [.leftArrow, .rightArrow], phases: [.down, .repeat]) { press in
            value = Self.step(value, by: press.key == .leftArrow ? -1 : 1, in: range)
            return .handled
        }
        .accessibilityElement()
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: value = Self.step(value, by: 1, in: range)
            case .decrement: value = Self.step(value, by: -1, in: range)
            @unknown default: break
            }
        }
    }

    /// Where the value is on the track, from 0 to 1.
    nonisolated static func fraction(of value: Double, in range: ClosedRange<Double>) -> Double {
        let length = range.upperBound - range.lowerBound
        guard length > 0, value.isFinite else { return 0 }
        return min(max((value - range.lowerBound) / length, 0), 1)
    }

    /// The value at a point of the track. The thumb center can reach both ends, and a point
    /// outside the track gives the end.
    nonisolated static func value(atX x: CGFloat, width: CGFloat, thumbSize: CGFloat,
                                  range: ClosedRange<Double>) -> Double {
        let track = width - thumbSize
        guard track > 0 else { return range.lowerBound }
        let fraction = min(max((x - thumbSize / 2) / track, 0), 1)
        return range.lowerBound + Double(fraction) * (range.upperBound - range.lowerBound)
    }

    /// One step of the arrow keys: a second, or a twentieth of a short range.
    nonisolated static func step(_ value: Double, by steps: Int, in range: ClosedRange<Double>) -> Double {
        let size = min(1, (range.upperBound - range.lowerBound) / 20)
        return min(max(value + Double(steps) * size, range.lowerBound), range.upperBound)
    }
}
