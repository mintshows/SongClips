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
