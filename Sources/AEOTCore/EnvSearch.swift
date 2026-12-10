import Foundation

/// Filters variables by a search query: matches the name or any of the values,
/// case-insensitively. An empty query matches everything.
public enum EnvSearch {
    public static func matches(_ variable: EnvVariable, query: String) -> Bool {
        matches(name: variable.name, values: variable.values, query: query)
    }

    public static func matches(name: String, values: [String], query: String) -> Bool {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return true }
        return name.localizedCaseInsensitiveContains(q) || values.contains { $0.localizedCaseInsensitiveContains(q) }
    }

    /// Keeps the items whose name or values match, in their original order.
    public static func filter<T>(_ items: [T], query: String, name: (T) -> String, values: (T) -> [String]) -> [T] {
        items.filter { matches(name: name($0), values: values($0), query: query) }
    }
}
