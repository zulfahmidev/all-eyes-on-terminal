import AppKit
import AEOTCore
import SwiftUI

struct TabCommands: Commands {
    @Environment(\.openWindow) private var openWindow

    private var store: TabStore? { TabStore.active }

    /// Flips a visibility preference (default shown).
    private static func toggle(_ key: String) {
        let shown = UserDefaults.standard.object(forKey: key) as? Bool ?? true
        UserDefaults.standard.set(!shown, forKey: key)
    }

    var body: some Commands {
        // Settings lives in the window's right panel (no window of its own).
        CommandGroup(replacing: .appSettings) {
            Button("Settings\u{2026}") { AppPanel.settingsCommand(openWindow: openWindow) }
                .keyboardShortcut(",")
        }
        CommandGroup(replacing: .newItem) {
            Button("New Tab") { store?.newTab() }
                .keyboardShortcut("t")
            Button("New Window") { openWindow(id: AEOTApp.mainWindowID) }
                .keyboardShortcut("n")
        }
        CommandGroup(replacing: .saveItem) {
            Button("Close Tab") { store?.requestCloseSelected() }
                .keyboardShortcut("w")
            Button("Close Window") { NSApp.keyWindow?.performClose(nil) }
                .keyboardShortcut("w", modifiers: [.command, .shift])
        }
        CommandGroup(replacing: .textEditing) {
            Button("Find in Output\u{2026}") { store?.selectedSession?.search.open() }
                .keyboardShortcut("f")
            Button("Find Next") { store?.selectedSession?.search.next() }
                .keyboardShortcut("g")
            Button("Find Previous") { store?.selectedSession?.search.previous() }
                .keyboardShortcut("g", modifiers: [.command, .shift])
        }
        CommandGroup(replacing: .sidebar) {
            Button("Toggle Tab List") { Self.toggle("sidebarVisible") }
                .keyboardShortcut("s", modifiers: [.command, .control])
            Button("Toggle Tab Panel") { AppPanel.toggle(.tab) }
                .keyboardShortcut("i", modifiers: [.command, .option])
        }
        CommandGroup(before: .windowList) {
            Button("Show Next Tab") { store?.selectNext() }
                .keyboardShortcut(.tab, modifiers: .control)
            Button("Show Previous Tab") { store?.selectPrevious() }
                .keyboardShortcut(.tab, modifiers: [.control, .shift])
            ForEach(1...9, id: \.self) { n in
                Button("Select Tab \(n)") { store?.select(index: n - 1) }
                    .keyboardShortcut(KeyEquivalent(Character("\(n)")), modifiers: .command)
            }
            Divider()
        }
    }
}
