import Foundation

/// Reads the current git branch without running git.
public enum GitBranch {
    public static func current(at directory: String) -> String? {
        gitDirectory(for: directory).flatMap(readHead)
    }

    /// Local branch names, read from the repository files (no git process, so it works
    /// without the Command Line Tools and can't hang). Recently changed loose refs first.
    public static func localBranches(at directory: String) -> [String] {
        guard let gitDir = gitDirectory(for: directory) else { return [] }
        let fm = FileManager.default
        // Linked worktrees keep refs in the common git directory.
        var refsRoot = gitDir
        if let common = try? String(contentsOf: gitDir.appendingPathComponent("commondir"), encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines), !common.isEmpty {
            refsRoot = common.hasPrefix("/") ? URL(fileURLWithPath: common) : gitDir.appendingPathComponent(common)
        }
        let heads = refsRoot.appendingPathComponent("refs/heads")
        var loose: [(String, Date)] = []
        if let walker = fm.enumerator(at: heads, includingPropertiesForKeys: [.isRegularFileKey, .contentModificationDateKey]) {
            for case let url as URL in walker {
                let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .contentModificationDateKey])
                guard values?.isRegularFile == true else { continue }
                let name = String(url.standardizedFileURL.path.dropFirst(heads.standardizedFileURL.path.count + 1))
                loose.append((name, values?.contentModificationDate ?? .distantPast))
            }
        }
        var names = loose.sorted { $0.1 > $1.1 }.map(\.0)
        var seen = Set(names)
        if let packed = try? String(contentsOf: refsRoot.appendingPathComponent("packed-refs"), encoding: .utf8) {
            let packedNames = packed.split(separator: "\n").compactMap { line -> String? in
                let parts = line.split(separator: " ", maxSplits: 1)
                guard parts.count == 2, parts[1].hasPrefix("refs/heads/") else { return nil }
                return String(parts[1].dropFirst("refs/heads/".count))
            }.sorted()
            for name in packedNames where !seen.contains(name) {
                names.append(name)
                seen.insert(name)
            }
        }
        return names.filter(GitBranches.isSafeName)
    }

    /// The repository's git directory for a folder inside it.
    static func gitDirectory(for directory: String) -> URL? {
        let fm = FileManager.default
        var dir: String? = URL(fileURLWithPath: directory).standardizedFileURL.path
        while let current = dir {
            let dotGit = (current as NSString).appendingPathComponent(".git")
            var isDir: ObjCBool = false
            if fm.fileExists(atPath: dotGit, isDirectory: &isDir) {
                let url = URL(fileURLWithPath: dotGit)
                return isDir.boolValue ? url : resolveGitFile(url, relativeTo: URL(fileURLWithPath: current, isDirectory: true))
            }
            dir = parentDirectory(of: current)
        }
        return nil
    }

    /// The folder above `path`, or nil at "/". Works on strings: on macOS 15
    /// `URL.deletingLastPathComponent()` turns "/" into "/..", so a URL-based climb never ends.
    static func parentDirectory(of path: String) -> String? {
        let parent = (path as NSString).deletingLastPathComponent
        return parent.isEmpty || parent == path ? nil : parent
    }

    private static func resolveGitFile(_ file: URL, relativeTo dir: URL) -> URL? {
        guard let text = try? String(contentsOf: file, encoding: .utf8),
              let line = text.split(separator: "\n").first, line.hasPrefix("gitdir:") else { return nil }
        let path = line.dropFirst("gitdir:".count).trimmingCharacters(in: .whitespaces)
        return path.hasPrefix("/") ? URL(fileURLWithPath: path) : dir.appendingPathComponent(path)
    }

    private static func readHead(_ gitDir: URL) -> String? {
        guard let head = try? String(contentsOf: gitDir.appendingPathComponent("HEAD"), encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines), !head.isEmpty else { return nil }
        if head.hasPrefix("ref: refs/heads/") { return String(head.dropFirst("ref: refs/heads/".count)) }
        if head.hasPrefix("ref: ") { return String(head.dropFirst("ref: ".count)) }
        return String(head.prefix(7))
    }
}
