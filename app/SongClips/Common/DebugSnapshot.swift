#if DEBUG
import AppKit

/// Test hook: `-SCSnapshot /path/out.png` saves a picture of the main window after
/// `-SCSnapshotDelay` seconds (default 6). It works when the screen is asleep or locked.
/// `-SCSnapshotWindow "title"` takes the window with that title in place of the first window.
/// `-SCSnapshotSize 900x600` makes the window this size first. The window keeps its minimum size.
/// `-SCActivate YES` makes the app active and the window key first, so a window capture shows an
/// active window. `-SCSnapshot none` does the window steps and saves no picture.
enum DebugSnapshot {
    @MainActor
    static func scheduleIfRequested() {
        guard let path = UserDefaults.standard.string(forKey: "SCSnapshot") else { return }
        let delay = UserDefaults.standard.double(forKey: "SCSnapshotDelay")
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(delay > 0 ? delay : 6))
            let title = UserDefaults.standard.string(forKey: "SCSnapshotWindow")
            guard let window = NSApp.windows.first(where: { window in
                      window.isVisible && window.contentView != nil && (title == nil || window.title == title)
                  }),
                  window.contentView != nil else { return }
            if let size = UserDefaults.standard.string(forKey: "SCSnapshotSize")?.split(separator: "x").compactMap({ Double($0) }),
               size.count == 2 {
                window.setContentSize(NSSize(width: size[0], height: size[1]))
                try? await Task.sleep(for: .seconds(1.5))
            }
            if UserDefaults.standard.bool(forKey: "SCActivate") {
                NSApp.activate(ignoringOtherApps: true)
                window.makeKeyAndOrderFront(nil)
                // A sheet on the window becomes the key window.
                window.attachedSheet?.makeKey()
                try? await Task.sleep(for: .seconds(0.5))
            }
            guard path != "none" else { return }
            guard let view = window.contentView?.superview ?? window.contentView,
                  let layer = view.layer else { return }
            // CALayer.render also draws layer-backed SwiftUI content, which cacheDisplay leaves out.
            let scale = window.backingScaleFactor
            let width = Int(view.bounds.width * scale), height = Int(view.bounds.height * scale)
            guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                          space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
            context.setFillColor(NSColor.windowBackgroundColor.cgColor)
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            context.scaleBy(x: scale, y: scale)
            if !view.isFlipped {
                // Layers draw top-down; a non-flipped root view needs no change.
            }
            layer.render(in: context)
            guard let image = context.makeImage() else { return }
            let rep = NSBitmapImageRep(cgImage: image)
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(filePath: path))
        }
    }
}
#endif
