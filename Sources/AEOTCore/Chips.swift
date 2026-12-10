import Foundation

/// Quotes text for zsh/bash. Plain text is single-quoted (`'` becomes `'\''`). Text with
/// control characters uses `$'…'` with `\xNN` escapes, so no raw control byte ever reaches
/// the shell's line editor (where e.g. ^U would erase the line and run what follows).
public enum ShellQuote {
    public static func quote(_ text: String) -> String {
        let hasControl = text.unicodeScalars.contains(where: isControl)
        guard hasControl else { return "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'" }
        var out = "$'"
        for scalar in text.unicodeScalars {
            switch scalar {
            case "'": out += "\\'"
            case "\\": out += "\\\\"
            case _ where isControl(scalar): out += String(format: "\\x%02X", scalar.value)
            default: out.unicodeScalars.append(scalar)
            }
        }
        return out + "'"
    }

    private static func isControl(_ s: Unicode.Scalar) -> Bool { s.value < 0x20 || s.value == 0x7f }
}

/// The folders above a path, nearest first, ending at "/".
public enum PathAncestors {
    public static func list(_ path: String) -> [String] {
        var current = path
        while current.count > 1, current.hasSuffix("/") { current.removeLast() }
        var result: [String] = []
        while current != "/" && !current.isEmpty {
            let parent = (current as NSString).deletingLastPathComponent
            let next = parent.isEmpty ? "/" : parent
            result.append(next)
            current = next
        }
        return result
    }
}

/// Node versions managed by nvm.
public enum NodeVersions {
    /// "vX.Y.Z" for an nvm-managed node, "system" for any other node, nil when there is none.
    public static func version(fromNodePath path: String?) -> String? {
        guard let path, !path.isEmpty else { return nil }
        let parts = path.split(separator: "/")
        if let i = parts.firstIndex(of: "node"), i > 0, parts[i - 1] == "versions", i + 1 < parts.count,
           parts[i + 1].hasPrefix("v") {
            return String(parts[i + 1])
        }
        return "system"
    }

    /// The nvm root ("…/.nvm") an nvm-managed node path lives under.
    public static func nvmRoot(fromNodePath path: String?) -> String? {
        guard let path, let range = path.range(of: "/versions/node/") else { return nil }
        return String(path[..<range.lowerBound])
    }

    /// Versions installed under `$NVM_DIR/versions/node`, newest first.
    public static func installed(in nvmDir: URL) -> [String] {
        let dir = nvmDir.appendingPathComponent("versions/node")
        let names = (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []
        return sort(names)
    }

    /// Keeps "vX.Y.Z" entries and sorts them newest first.
    public static func sort(_ versions: [String]) -> [String] {
        let parsed = versions.compactMap { v -> (String, [Int])? in
            guard v.hasPrefix("v") else { return nil }
            let nums = v.dropFirst().split(separator: ".").compactMap { Int($0) }
            return nums.count == 3 ? (v, nums) : nil
        }
        return parsed.sorted { $0.1.lexicographicallyPrecedes($1.1) == false && $0.1 != $1.1 }.map(\.0)
    }
}

/// Local git branches.
public enum GitBranches {
    /// Parses `git for-each-ref --format=%(refname:short) refs/heads` output.
    public static func parse(_ output: String) -> [String] {
        output.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter(isSafeName)
    }

    /// Names AEOT can pass to git commands: a ref may legally start with "-", and then
    /// `git checkout <name>` would read it as an option (e.g. "-f" discards changes).
    public static func isSafeName(_ name: String) -> Bool {
        !name.isEmpty && !name.hasPrefix("-")
    }
}

/// Helpers for the chip pickers.
public enum ChipFilter {
    /// Items containing the query (case-insensitive, trimmed), in their original order.
    public static func filter(_ items: [String], query: String) -> [String] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return items }
        return items.filter { $0.localizedCaseInsensitiveContains(q) }
    }

    /// The folder chip's label: just the current folder's name ("~" for home).
    public static func folderName(_ path: String, home: String) -> String {
        TabTitle.title(forDirectory: path, home: home, fallback: "~")
    }
}

/// Whether a folder belongs to a Node.js project (for showing the node chip).
public enum NodeProject {
    static let markers = ["package.json", ".nvmrc", ".node-version"]

    /// Looks in `dir` and its parents, stopping at a repository root, the home folder or "/".
    public static func isNodeProject(_ dir: String, home: String, fileExists: (String) -> Bool) -> Bool {
        var current = dir
        while true {
            if markers.contains(where: { fileExists("\(current)/\($0)") }) { return true }
            if current == home || current == "/" || fileExists("\(current)/.git") { return false }
            let parent = (current as NSString).deletingLastPathComponent
            if parent.isEmpty || parent == current { return false }
            current = parent
        }
    }
}
