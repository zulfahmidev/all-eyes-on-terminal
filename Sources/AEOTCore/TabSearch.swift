import Foundation

/// The sidebar's tab search: a tab matches when its name, folder or git branch contains
/// the query (trimmed, case-insensitive). An empty query matches every tab.
public enum TabSearch {
    public static func matches(_ query: String, title: String, path: String, branch: String?) -> Bool {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return true }
        return [title, path, branch ?? ""].contains { $0.localizedCaseInsensitiveContains(q) }
    }
}
