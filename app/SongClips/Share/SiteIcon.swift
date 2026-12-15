import SwiftUI

extension SocialSite {
    /// The site icon in the asset catalog (from Simple Icons, see THIRD_PARTY_NOTICES.md).
    var iconAssetName: String { "site-\(rawValue)" }

    /// The brand color (from Simple Icons). Nil means the primary text color: X, Threads and TikTok are black.
    var brandColor: Color? {
        switch self {
        case .bluesky: Color(hex: 0x1185FE)
        case .mastodon: Color(hex: 0x6364FF)
        case .facebook: Color(hex: 0x0866FF)
        case .instagram: Color(hex: 0xFF0069)
        case .threads, .x, .tiktok: nil
        }
    }
}

/// The icon of a social site in its brand color.
struct SiteIcon: View {
    var site: SocialSite
    var size: CGFloat = 18

    var body: some View {
        Image(site.iconAssetName)
            .resizable()
            .scaledToFit()
            .frame(width: size, height: size)
            .foregroundStyle(site.brandColor.map(AnyShapeStyle.init) ?? AnyShapeStyle(.primary))
            .accessibilityHidden(true)
    }
}
