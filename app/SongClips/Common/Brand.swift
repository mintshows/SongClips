import AppKit
import SwiftUI

// The brand color (issue #74). The app no longer tints the whole window, so selections and
// controls use the accent color that the user chose in System Settings. Only brand content uses
// the brand color: the Make button and the empty states. As Things 3 and Bear do.
extension Color {
    /// The system orange. It changes for dark mode and for Increase Contrast.
    static let brand = Color(nsColor: .systemOrange)
}

extension ShapeStyle where Self == Color {
    static var brand: Color { Color.brand }
}
