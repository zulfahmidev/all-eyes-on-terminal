import Foundation

/// What the window's right panel shows: nothing, the selected tab's panel, or Settings.
/// One value for every tab and window.
public enum RightPanelMode: String, CaseIterable, Sendable {
    case closed, tab, settings

    /// Preference key of the current mode.
    public static let storageKey = "rightPanel"
    /// The old show/hide flag of the tab panel, read once to migrate.
    public static let legacyKey = "inspectorVisible"

    /// The mode after the icon (or menu item) for `button` is pressed: the active one closes
    /// the panel, another one switches to it.
    public func pressing(_ button: RightPanelMode) -> RightPanelMode {
        button == self ? .closed : button
    }

    /// The mode after Settings… (⌘,) or another way to open Settings from the menus: a toggle
    /// while a window is on screen; with none, Settings is shown (a window comes up for it).
    public func settingsCommand(windowShown: Bool) -> RightPanelMode {
        windowShown ? pressing(.settings) : .settings
    }

    /// The stored mode, or (missing / unknown) the one the legacy flag stands for: shown or
    /// missing → the tab panel, hidden → closed.
    public static func resolve(stored: String?, legacyVisible: Bool?) -> RightPanelMode {
        if let stored, let mode = RightPanelMode(rawValue: stored) { return mode }
        return legacyVisible == false ? .closed : .tab
    }
}
