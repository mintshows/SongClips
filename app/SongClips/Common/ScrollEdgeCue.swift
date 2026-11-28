import AppKit
import SwiftUI

/// A cue that a scroll view has more content below its bottom edge. macOS hides the overlay
/// scroll bars until the user scrolls, so a pane that cuts a row at the bottom looks finished.
/// The cue is a soft fade at the bottom edge. It goes away when the user is at the end.
enum ScrollEdgeCue {
    /// The height of the fade at the bottom edge.
    static let fadeHeight: CGFloat = 28

    /// Content that is closer to the edge than this does not count as cut, so a rounding
    /// difference at the end does not keep the fade.
    static let tolerance: CGFloat = 1

    /// True when the content continues below the visible area. `visibleMaxY` is the bottom of
    /// the visible area in content coordinates (the offset plus the container height).
    /// The bottom inset is part of the scroll range.
    nonisolated static func continuesBelow(contentHeight: CGFloat, bottomInset: CGFloat = 0,
                                           visibleMaxY: CGFloat) -> Bool {
        guard contentHeight > 0 else { return false }
        return visibleMaxY < contentHeight + bottomInset - tolerance
    }

    nonisolated static func continuesBelow(_ geometry: ScrollGeometry) -> Bool {
        continuesBelow(contentHeight: geometry.contentSize.height, bottomInset: geometry.contentInsets.bottom,
                       visibleMaxY: geometry.contentOffset.y + geometry.containerSize.height)
    }
}

private struct BottomScrollCue: ViewModifier {
    var background: Color
    @State private var continuesBelow = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .onScrollGeometryChange(for: Bool.self, of: ScrollEdgeCue.continuesBelow) { _, new in
                continuesBelow = new
            }
            .scrollIndicatorsFlash(onAppear: true)
            .overlay(alignment: .bottom) {
                LinearGradient(colors: [background.opacity(0), background], startPoint: .top, endPoint: .bottom)
                    .frame(height: ScrollEdgeCue.fadeHeight)
                    .opacity(continuesBelow ? 1 : 0)
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: continuesBelow)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
    }
}

extension View {
    /// Shows a soft fade at the bottom edge of this scroll view while its content continues
    /// below the visible area, and flashes the scroll bars when it appears. `background` is the
    /// color of the pane behind the scroll view.
    func bottomScrollCue(background: Color = Color(nsColor: .windowBackgroundColor)) -> some View {
        modifier(BottomScrollCue(background: background))
    }
}
