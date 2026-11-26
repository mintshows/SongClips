import AppKit

/// A progress bar on the Dock icon while clips render (issue #69).
@MainActor
enum DockProgress {
    private static var view: DockProgressView?

    /// Shows the progress, from 0 to 1. Nil shows the plain app icon.
    static func show(_ progress: Double?) {
        let tile = NSApp.dockTile
        guard let progress else {
            if view != nil {
                view = nil
                tile.contentView = nil
                tile.display()
            }
            return
        }
        let view = view ?? DockProgressView(frame: NSRect(origin: .zero, size: tile.size))
        if self.view == nil {
            self.view = view
            tile.contentView = view
        }
        view.progress = progress
        tile.display()
    }
}

/// The app icon with a bar at the bottom.
private final class DockProgressView: NSView {
    var progress: Double = 0

    override func draw(_ dirtyRect: NSRect) {
        NSApp.applicationIconImage.draw(in: bounds)
        let bar = NSRect(x: bounds.width * 0.12, y: bounds.height * 0.08, width: bounds.width * 0.76, height: bounds.height * 0.1)
        let radius = bar.height / 2
        NSColor.black.withAlphaComponent(0.55).setFill()
        NSBezierPath(roundedRect: bar, xRadius: radius, yRadius: radius).fill()
        let inset = bar.insetBy(dx: bar.height * 0.18, dy: bar.height * 0.18)
        var fill = inset
        fill.size.width = max(inset.height, inset.width * min(1, max(0, progress)))
        NSColor.systemOrange.setFill()
        NSBezierPath(roundedRect: fill, xRadius: inset.height / 2, yRadius: inset.height / 2).fill()
    }
}
