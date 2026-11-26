import SwiftUI
import Testing
@testable import SongClips

/// The menu bar shortcuts (issue #66).
@Suite("Menu commands")
struct MenuCommandTests {
    private static func key(_ character: Character, _ modifiers: EventModifiers) -> String {
        "\(modifiers.rawValue)-\(character)"
    }

    private static func key(_ shortcut: AppShortcut) -> String { key(shortcut.key.character, shortcut.modifiers) }

    @Test func noTwoShortcutsAreTheSame() {
        let keys = AppShortcut.allCases.map(Self.key)
        #expect(Set(keys).count == keys.count)
    }

    @Test func noShortcutTakesAStandardMacShortcut() {
        // Edit, window, app and view shortcuts of macOS, and the ones that SidebarCommands and
        // InspectorCommands add.
        let standard: [(Character, EventModifiers)] = [
            ("c", .command), ("v", .command), ("x", .command), ("z", .command), ("z", [.command, .shift]),
            ("a", .command), ("f", .command), ("g", .command), ("q", .command), ("w", .command),
            ("w", [.command, .option]), ("h", .command), ("h", [.command, .option]), ("m", .command),
            (",", .command), ("?", .command), ("s", [.command, .control]), ("i", [.command, .control]),
            ("f", [.command, .control]), ("t", .command), ("o", .command), ("s", .command), ("p", .command),
        ]
        let taken = Set(standard.map { Self.key($0.0, $0.1) })
        for shortcut in AppShortcut.allCases {
            #expect(!taken.contains(Self.key(shortcut)), "\(shortcut)")
        }
    }

    @Test func eachShortcutHasCommand() {
        // A key without ⌘ would also catch the typing in text fields, such as the lyrics editor.
        for shortcut in AppShortcut.allCases {
            #expect(shortcut.modifiers.contains(.command), "\(shortcut)")
        }
    }
}
