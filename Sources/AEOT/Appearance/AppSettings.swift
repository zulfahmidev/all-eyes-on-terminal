import AppKit
import AEOTCore

/// The app-wide settings instance and how the theme maps onto AppKit.
@MainActor
enum AppSettings {
    static let shared = SettingsStore()

    static func applyTheme(_ theme: ThemeChoice) {
        switch theme {
        case .system: NSApp.appearance = nil
        case .light: NSApp.appearance = NSAppearance(named: .aqua)
        case .dark: NSApp.appearance = NSAppearance(named: .darkAqua)
        }
    }
}
