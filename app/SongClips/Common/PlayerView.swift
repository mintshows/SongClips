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
            Button(action: togglePlay) {
                Label(isPlaying ? "Pause" : "Play", systemImage: isPlaying ? "pause.fill" : "play.fill")
                    .labelStyle(.iconOnly)
                    .imageScale(.large)
                    .foregroundStyle(.primary)
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .help(isPlaying ? "Pause the clip" : "Play the clip")

            Text(position.elapsedText)
                .foregroundStyle(.secondary)
            Slider(value: scrubPosition, in: position.range, onEditingChanged: scrub)
                .controlSize(.small)
                .accessibilityLabel("Playback position")
                .accessibilityValue("\(position.elapsedText) of \(position.durationText)")
            Text(position.durationText)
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
