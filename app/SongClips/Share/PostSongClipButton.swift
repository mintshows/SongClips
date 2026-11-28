import SwiftUI

/// The mark of the app icon (the trim frame and the clip waveform) as a template image, so it
/// takes the color of the text around it. The source is brand/icon-default-small.svg.
struct SongClipMark: View {
    var body: some View {
        Image("SongClipMark")
            .resizable()
            .scaledToFit()
            .accessibilityHidden(true)
    }
}

/// The main action for a clip: it opens the Post Song Clip window, where the caption, the links
/// and the sites are all in one place. It uses the accent color and a large size, so it is the
/// first thing to see in the inspector.
struct PostSongClipButton: View {
    var action: () -> Void

    nonisolated static let title = "Post Song Clip"

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                SongClipMark()
                    .frame(height: 18)
                Text(Self.title)
                    .fontWeight(.semibold)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.extraLarge)
        .help("Write the post, choose the links and the sites, then post the clip")
    }
}

#Preview {
    PostSongClipButton {}
        .frame(width: 280)
        .padding()
}
