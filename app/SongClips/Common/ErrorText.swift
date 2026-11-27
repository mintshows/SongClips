import SwiftUI

/// A short error message: the text in the primary color, and the color only on the symbol.
/// Orange or red text is hard to read on a light background.
struct ErrorText: View {
    var message: String
    var symbolColor: Color = .orange

    init(_ message: String, symbolColor: Color = .orange) {
        self.message = message
        self.symbolColor = symbolColor
    }

    var body: some View {
        Label {
            Text(message).foregroundStyle(.primary)
        } icon: {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(symbolColor)
        }
    }
}
