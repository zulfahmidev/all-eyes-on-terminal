import AppKit
import AEOTCore
import SwiftUI

/// The window's right panel (closed / Tab Panel / Settings), the same for every tab and
/// window. Views read it with `@AppStorage(RightPanelMode.storageKey)`.
@MainActor
enum AppPanel {
    static let settingsWidthKey = "settingsPanelWidth"
    static let settingsWidthRange: ClosedRange<Double> = 300...560
    static let settingsDefaultWidth: Double = 380

    static var mode: RightPanelMode {
        get { RightPanelMode(rawValue: UserDefaults.standard.string(forKey: RightPanelMode.storageKey) ?? "") ?? .tab }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: RightPanelMode.storageKey) }
    }

    /// Once at launch: turns the old tab-panel flag into a mode when none is stored yet.
    static func migrate() {
        let defaults = UserDefaults.standard
        let stored = defaults.string(forKey: RightPanelMode.storageKey)
        guard stored.flatMap(RightPanelMode.init(rawValue:)) == nil else { return }
        let legacy = defaults.object(forKey: RightPanelMode.legacyKey) as? Bool
        mode = RightPanelMode.resolve(stored: stored, legacyVisible: legacy)
    }

    /// A header icon or menu item: the active mode closes the panel, another one switches.
    static func toggle(_ button: RightPanelMode) {
        mode = mode.pressing(button)
    }

    /// Settings… (⌘,): toggles Settings; with no window on screen, brings one up showing it.
    static func settingsCommand(openWindow: OpenWindowAction) {
        let shown = hasWindowOnScreen
        mode = mode.settingsCommand(windowShown: shown)
        if !shown { bringWindowForward(openWindow: openWindow) }
    }

    /// Shows Settings on `page` (and a window for it when none is on screen).
    static func openSettings(_ page: SettingsPage, openWindow: OpenWindowAction? = nil) {
        SettingsPage.select(page)
        mode = .settings
        if let openWindow, !hasWindowOnScreen { bringWindowForward(openWindow: openWindow) }
    }

    /// A main window that is open and not minimized.
    private static var hasWindowOnScreen: Bool {
        TabStore.allStores.contains { store in
            guard !store.isClosed, let window = store.window else { return false }
            return window.isVisible && !window.isMiniaturized
        }
    }

    /// Restores a minimized main window, or opens a new one.
    private static func bringWindowForward(openWindow: OpenWindowAction) {
        if let window = TabStore.allStores.first(where: { !$0.isClosed && $0.window?.isMiniaturized == true })?.window {
            window.deminiaturize(nil)
            window.makeKeyAndOrderFront(nil)
        } else {
            openWindow(id: AEOTApp.mainWindowID)
        }
    }

    static func showTabPanel() {
        mode = .tab
    }
}
