import SwiftUI

/// The About window (issue #153). It takes the place of the standard About panel, so it can
/// show the release stage and who makes the app.
struct AboutView: View {
    var body: some View {
        VStack(spacing: 0) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 96, height: 96)
                .accessibilityHidden(true)
                .padding(.bottom, 8)
            wordmark
            Text(AppInfo.versionText)
                .font(.callout)
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
                .padding(.top, 2)

            Divider()
                .frame(width: 120)
                .padding(.vertical, 18)

            Image("MintShowsLogo")
                .resizable()
                .scaledToFit()
                .frame(width: 120)
                .accessibilityLabel("Mint Shows logo")
                .padding(.bottom, 10)
            Text("By Mint Shows")
                .font(.callout)
            Link("mintshows.com", destination: AppInfo.websiteURL)
                .font(.callout)
                .padding(.top, 2)

            Text(AppInfo.copyright)
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.top, 18)
        }
        .multilineTextAlignment(.center)
        // About as wide as the standard About panel.
        .frame(minWidth: 220)
        .padding(.horizontal, 32)
        .padding(.top, 8)
        .padding(.bottom, 24)
        .fixedSize()
    }

    /// The name in the style of the wordmark (brand/wordmark-*.svg): SF Pro Rounded, with
    /// "Song" at weight 500 and "Clips" at weight 800. It is text, so it is sharp in both modes.
    private var wordmark: some View {
        Text("\(Text("Song").fontWeight(.medium)) \(Text("Clips").fontWeight(.heavy))")
            .font(.system(size: 26, design: .rounded))
            .tracking(-0.3)
            .accessibilityLabel(AppInfo.name)
    }
}

#Preview {
    AboutView()
}
