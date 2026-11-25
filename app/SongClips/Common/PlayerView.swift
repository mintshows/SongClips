import AVKit
import SwiftUI

/// An AppKit player view. The SwiftUI `VideoPlayer` stopped the app when it first appeared
/// (a crash in the AVKit SwiftUI overlay), so the app uses `AVPlayerView` directly.
struct PlayerView: NSViewRepresentable {
    var player: AVPlayer?

    func makeNSView(context: Context) -> AVPlayerView {
        let view = AVPlayerView()
        view.controlsStyle = .inline
        view.videoGravity = .resizeAspect
        view.showsFullScreenToggleButton = true
        return view
    }

    func updateNSView(_ view: AVPlayerView, context: Context) {
        if view.player !== player { view.player = player }
    }
}
