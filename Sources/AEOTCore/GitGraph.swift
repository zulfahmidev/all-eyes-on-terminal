import Foundation

public struct GitCommit: Equatable, Identifiable {
    public var hash: String
    public var shortHash: String
    public var subject: String
    public var author: String
    public var date: Date
    public var parents: [String]
    public var id: String { hash }
    public var isMerge: Bool { parents.count > 1 }

    public init(hash: String, shortHash: String, subject: String, author: String, date: Date, parents: [String]) {
        self.hash = hash; self.shortHash = shortHash; self.subject = subject
        self.author = author; self.date = date; self.parents = parents
    }
}

/// Parses `git log --format=GitLogParser.format`. Fields are NUL-separated: a commit
/// subject or author can contain any other byte (including ASCII separators), so only
/// NUL splits them unambiguously. Records whose hashes aren't hex are dropped, since
/// hashes end up in commands the user runs.
public enum GitLogParser {
    public static let format = "%H%x00%h%x00%ct%x00%P%x00%an%x00%s%x00"
    static let fieldCount = 6

    public static func parse(_ output: String) -> [GitCommit] {
        let tokens = output.split(separator: "\u{0}", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .newlines) }
        var commits: [GitCommit] = []
        var i = 0
        while i + fieldCount <= tokens.count {
            let f = Array(tokens[i..<(i + fieldCount)])
            i += fieldCount
            let parents = f[3].split(separator: " ").map(String.init)
            guard isHash(f[0]), isHash(f[1]), parents.allSatisfy(isHash) else { continue }
            commits.append(GitCommit(hash: f[0], shortHash: f[1], subject: f[5], author: f[4],
                                     date: Date(timeIntervalSince1970: TimeInterval(f[2]) ?? 0), parents: parents))
        }
        return commits
    }

    /// `git log --left-right --format=markedFormat A...B`: each record starts with git's
    /// side mark ("<" only in A, ">" only in B; "=" patch-equal ones are skipped).
    public static let markedFormat = "%m%x00" + format

    /// Splits a `--left-right` log by side, keeping at most `limit` commits per side.
    public static func parseSides(_ output: String, limit: Int) -> (left: [GitCommit], right: [GitCommit]) {
        let tokens = output.split(separator: "\u{0}", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .newlines) }
        var left: [GitCommit] = [], right: [GitCommit] = []
        var i = 0
        while i + fieldCount + 1 <= tokens.count {
            let mark = tokens[i]
            let f = Array(tokens[(i + 1)...(i + fieldCount)])
            i += fieldCount + 1
            let parents = f[3].split(separator: " ").map(String.init)
            guard isHash(f[0]), isHash(f[1]), parents.allSatisfy(isHash) else { continue }
            let commit = GitCommit(hash: f[0], shortHash: f[1], subject: f[5], author: f[4],
                                   date: Date(timeIntervalSince1970: TimeInterval(f[2]) ?? 0), parents: parents)
            if mark == "<", left.count < limit { left.append(commit) }
            if mark == ">", right.count < limit { right.append(commit) }
        }
        return (left, right)
    }

    /// A (possibly abbreviated) hex object name.
    public static func isHash(_ s: String) -> Bool {
        (4...64).contains(s.utf8.count) && s.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
    }
}

/// A merge / cherry-pick / revert that stopped (usually on conflicts).
public enum GitOperation: Equatable {
    case merge, cherryPick, revert

    public static func detect(gitDirectory: URL) -> GitOperation? {
        let fm = FileManager.default
        if fm.fileExists(atPath: gitDirectory.appendingPathComponent("MERGE_HEAD").path) { return .merge }
        if fm.fileExists(atPath: gitDirectory.appendingPathComponent("CHERRY_PICK_HEAD").path) { return .cherryPick }
        if fm.fileExists(atPath: gitDirectory.appendingPathComponent("REVERT_HEAD").path) { return .revert }
        return nil
    }

    /// The git subcommand (`git <command> --continue / --abort`).
    public var command: String {
        switch self {
        case .merge: "merge"
        case .cherryPick: "cherry-pick"
        case .revert: "revert"
        }
    }

    public var title: String {
        switch self {
        case .merge: "Merge"
        case .cherryPick: "Cherry-pick"
        case .revert: "Revert"
        }
    }
}

public enum GitCompare {
    /// The branch to compare against by default: main, master, develop, else any other.
    public static func defaultBranch(current: String?, candidates: [String]) -> String? {
        let others = candidates.filter { $0 != current }
        for preferred in ["main", "master", "develop", "origin/main", "origin/master", "origin/develop"] where others.contains(preferred) {
            return preferred
        }
        return others.first
    }

    /// Hashes to cherry-pick, oldest first (git log lists newest first).
    public static func cherryPickOrder(selected: Set<String>, listedNewestFirst: [GitCommit]) -> [String] {
        listedNewestFirst.reversed().filter { selected.contains($0.hash) }.map(\.hash)
    }
}

extension GitBranch {
    /// The repository's git directory (for detecting merges/cherry-picks in progress).
    public static func gitDirectoryURL(for directory: String) -> URL? { gitDirectory(for: directory) }
}
