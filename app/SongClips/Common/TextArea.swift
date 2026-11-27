import SwiftUI

extension View {
    /// Gives a TextEditor the look of a standard text area: the text background, a clear border,
    /// and the focus ring when it has keyboard focus.
    func textAreaStyle(isFocused: Bool) -> some View {
        scrollContentBackground(.hidden)
            .padding(6)
            .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.tertiary))
            .overlay {
                // The focus ring is outside the border, as on a text field.
                RoundedRectangle(cornerRadius: 9)
                    .strokeBorder(Color(nsColor: .keyboardFocusIndicatorColor), lineWidth: 3)
                    .padding(-3)
                    .opacity(isFocused ? 1 : 0)
                    .allowsHitTesting(false)
            }
    }
}
