import SwiftUI

extension LinkService {
    /// The brand icon in the asset catalog (from Simple Icons, see THIRD_PARTY_NOTICES.md),
    /// or nil when the service uses an SF Symbol.
    var iconAssetName: String? {
        switch self {
        case .songlink, .amazonMusic: nil
        case .appleMusic: "service-applemusic"
        case .youtubeMusic: "service-youtubemusic"
        default: "service-\(rawValue)"
        }
    }

    /// The SF Symbol for a service without a brand icon.
    /// Simple Icons removed Amazon Music in version 15, so it is not used.
    var fallbackSymbol: String {
        self == .songlink ? "link" : "music.note"
    }

    /// The brand color (from Simple Icons). Nil means the primary text color: song.link and
    /// Amazon Music have no brand icon, and the Tidal color is black.
    var brandColor: Color? {
        switch self {
        case .spotify: Color(hex: 0x1ED760)
        case .appleMusic: Color(hex: 0xFA243C)
        case .youtubeMusic, .youtube: Color(hex: 0xFF0000)
        case .deezer: Color(hex: 0xA238FF)
        case .pandora: Color(hex: 0x224099)
        case .soundcloud: Color(hex: 0xFF5500)
        case .bandcamp: Color(hex: 0x408294)
        case .songlink, .tidal, .amazonMusic: nil
        }
    }
}

/// The icon of a service: the brand icon in the brand color, or gray when the service has no link.
struct ServiceIcon: View {
    var service: LinkService
    var isAvailable = true

    var body: some View {
        image
            .resizable()
            .scaledToFit()
            .frame(width: 14, height: 14)
            .foregroundStyle(style)
            .opacity(isAvailable ? 1 : 0.45)
            .accessibilityHidden(true)
    }

    private var image: Image {
        if let name = service.iconAssetName { Image(name) } else { Image(systemName: service.fallbackSymbol) }
    }

    private var style: AnyShapeStyle {
        guard isAvailable else { return AnyShapeStyle(.secondary) }
        return service.brandColor.map(AnyShapeStyle.init) ?? AnyShapeStyle(.primary)
    }
}

extension Color {
    /// A color from a hex value, for example 0x1ED760.
    init(hex: UInt32) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255)
    }
}
