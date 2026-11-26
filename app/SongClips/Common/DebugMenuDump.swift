#if DEBUG
import AppKit

/// Test hook: `-SCMenuDump /path/out.json` writes the menu bar of the app as JSON after
/// `-SCSnapshotDelay` seconds (default 6): the title and the shortcut of each item. It does not
/// write which items are on: SwiftUI sets that only when the user opens a menu.
/// The Mac polish page uses it to show the menus before and after a change.
enum DebugMenuDump {
    @MainActor
    static func scheduleIfRequested() {
        guard let path = UserDefaults.standard.string(forKey: "SCMenuDump") else { return }
        let delay = UserDefaults.standard.double(forKey: "SCSnapshotDelay")
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(delay > 0 ? delay : 6))
            guard let menu = NSApp.mainMenu else { return }
            let tree = menu.items.map(item)
            guard let data = try? JSONSerialization.data(withJSONObject: tree, options: [.prettyPrinted, .sortedKeys]) else { return }
            try? data.write(to: URL(filePath: path))
        }
    }

    /// Test hook: `-SCOpenMenu Edit` opens that menu of the menu bar over the window after
    /// `-SCSnapshotDelay` seconds plus one, so a screen capture shows the item names, for
    /// example "Undo Delete Clip".
    @MainActor
    static func openMenuIfRequested() {
        guard let title = UserDefaults.standard.string(forKey: "SCOpenMenu") else { return }
        let delay = UserDefaults.standard.double(forKey: "SCSnapshotDelay")
        Task { @MainActor in
            try? await Task.sleep(for: .seconds((delay > 0 ? delay : 6) + 1))
            // The menu items act on the key window, so the app must be active.
            let window = NSApp.windows.first { $0.isVisible && $0.canBecomeKey }
            NSApp.activate(ignoringOtherApps: true)
            window?.makeKeyAndOrderFront(nil)
            try? await Task.sleep(for: .milliseconds(500))
            guard let menu = NSApp.mainMenu?.items.first(where: { $0.title == title })?.submenu,
                  let view = window?.contentView else { return }
            let top = view.isFlipped ? 110 : view.bounds.height - 110
            menu.popUp(positioning: nil, at: NSPoint(x: 230, y: top), in: view)
        }
    }

    @MainActor
    private static func item(_ item: NSMenuItem) -> [String: Any] {
        if item.isSeparatorItem { return ["separator": true] }
        var result: [String: Any] = ["title": item.title]
        if let submenu = item.submenu {
            result["items"] = submenu.items.filter { !$0.isHidden }.map(Self.item)
        }
        if !item.keyEquivalent.isEmpty { result["shortcut"] = shortcut(item) }
        if item.state == .on { result["checked"] = true }
        return result
    }

    /// "⇧⌘I"
    private static func shortcut(_ item: NSMenuItem) -> String {
        let flags = item.keyEquivalentModifierMask
        var text = ""
        if flags.contains(.control) { text += "⌃" }
        if flags.contains(.option) { text += "⌥" }
        if flags.contains(.shift) || item.keyEquivalent != item.keyEquivalent.lowercased() { text += "⇧" }
        if flags.contains(.command) { text += "⌘" }
        let names: [String: String] = [
            "\u{1C}": "←", "\u{1D}": "→", "\u{1E}": "↑", "\u{1F}": "↓", "\r": "↩", "\u{8}": "⌫", "\u{7F}": "⌫",
            "\u{F702}": "←", "\u{F703}": "→", "\u{F700}": "↑", "\u{F701}": "↓", " ": "Space", "\u{1B}": "⎋",
        ]
        return text + (names[item.keyEquivalent] ?? item.keyEquivalent.uppercased())
    }
}
#endif
