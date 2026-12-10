import Foundation

/// Folders recently used in any tab (most recent first), for the folder chip menu.
@MainActor
enum RecentDirectories {
    private static let key = "recentDirectories"
    static let limit = 10

    static var all: [String] { UserDefaults.standard.stringArray(forKey: key) ?? [] }

    static func add(_ path: String) {
        guard path != NSHomeDirectory() else { return }
        var list = all.filter { $0 != path }
        list.insert(path, at: 0)
        UserDefaults.standard.set(Array(list.prefix(limit)), forKey: key)
    }
}
