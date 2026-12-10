import Foundation

/// Pages of the Settings panel.
enum SettingsPage: String, CaseIterable, Identifiable {
    case preferences, workspaces, environments, aliases, ai

    static let storageKey = "settingsPage"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .preferences: "Preferences"
        case .workspaces: "Workspaces"
        case .environments: "Environments"
        case .aliases: "Aliases"
        case .ai: "AI"
        }
    }

    var icon: String {
        switch self {
        case .preferences: "slider.horizontal.3"
        case .workspaces: "square.stack.3d.up"
        case .environments: "list.bullet.rectangle"
        case .aliases: "text.word.spacing"
        case .ai: "sparkles"
        }
    }

    /// Makes Settings show `page` (now if it is open, otherwise the next time).
    static func select(_ page: SettingsPage) {
        UserDefaults.standard.set(page.rawValue, forKey: storageKey)
    }
}
