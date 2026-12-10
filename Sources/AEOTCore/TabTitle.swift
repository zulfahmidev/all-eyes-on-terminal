import Foundation

/// Names a terminal tab and its header path from the shell's working directory.
public enum TabTitle {
    /// Short tab name: "~" for home, "/" for root, otherwise the last path component.
    public static func title(forDirectory dir: String?, home: String, fallback: String) -> String {
        guard let dir, !dir.isEmpty else { return fallback }
        let normalized = trimTrailingSlash(dir)
        if normalized == trimTrailingSlash(home) { return "~" }
        if normalized.isEmpty { return "/" }
        return (normalized as NSString).lastPathComponent
    }

    /// Full path with the home directory abbreviated to "~".
    public static func displayPath(_ dir: String?, home: String) -> String {
        guard let dir, !dir.isEmpty else { return "" }
        let path = trimTrailingSlash(dir)
        let home = trimTrailingSlash(home)
        if home.isEmpty { return path.isEmpty ? "/" : path }
        if path == home { return "~" }
        if path.hasPrefix(home + "/") { return "~" + path.dropFirst(home.count) }
        return path.isEmpty ? "/" : path
    }

    private static func trimTrailingSlash(_ s: String) -> String {
        var s = s
        while s.hasSuffix("/") { s.removeLast() }
        return s
    }
}
