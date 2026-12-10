import Foundation

/// One changed file in `git status`.
public struct GitFileChange: Equatable, Identifiable {
    public var path: String
    /// Single-letter status: M, A, D, R, C, T, U (conflict) or ? (untracked).
    public var code: String
    /// For renames/copies: the old path.
    public var originalPath: String?
    public var id: String { code + ":" + path }
}

/// The repository state shown in the Source Control panel.
public struct GitStatus: Equatable {
    public var branch: String?
    public var headOID: String?
    public var upstream: String?
    public var ahead = 0
    public var behind = 0
    public var staged: [GitFileChange] = []
    public var unstaged: [GitFileChange] = []
    public var untracked: [GitFileChange] = []

    public var isClean: Bool { staged.isEmpty && unstaged.isEmpty && untracked.isEmpty }
}

/// Parses `git status --porcelain=v2 --branch -z`.
public enum GitStatusParser {
    public static func parse(_ output: String) -> GitStatus {
        var status = GitStatus()
        var records = output.split(separator: "\0", omittingEmptySubsequences: true).map(String.init)[...]
        while let record = records.popFirst() {
            if record.hasPrefix("# ") {
                parseHeader(record, into: &status)
                continue
            }
            switch record.first {
            case "1":
                let f = record.split(separator: " ", maxSplits: 8).map(String.init)
                guard f.count == 9 else { continue }
                add(xy: f[1], path: f[8], original: nil, to: &status)
            case "2":
                let f = record.split(separator: " ", maxSplits: 9).map(String.init)
                guard f.count == 10 else { continue }
                add(xy: f[1], path: f[9], original: records.popFirst(), to: &status)
            case "u":
                let f = record.split(separator: " ", maxSplits: 10).map(String.init)
                guard f.count == 11 else { continue }
                status.unstaged.append(GitFileChange(path: f[10], code: "U"))
            case "?":
                status.untracked.append(GitFileChange(path: String(record.dropFirst(2)), code: "?"))
            default:
                continue
            }
        }
        return status
    }

    private static func parseHeader(_ line: String, into status: inout GitStatus) {
        let parts = line.dropFirst(2).split(separator: " ", maxSplits: 1).map(String.init)
        guard parts.count == 2 else { return }
        switch parts[0] {
        case "branch.oid": status.headOID = parts[1]
        case "branch.head": status.branch = parts[1] == "(detached)" ? nil : parts[1]
        case "branch.upstream": status.upstream = parts[1]
        case "branch.ab":
            let ab = parts[1].split(separator: " ")
            status.ahead = ab.first.flatMap { Int($0.dropFirst()) } ?? 0
            status.behind = ab.dropFirst().first.flatMap { Int($0.dropFirst()) } ?? 0
        default: break
        }
    }

    private static func add(xy: String, path: String, original: String?, to status: inout GitStatus) {
        let x = xy.first.map(String.init) ?? "."
        let y = xy.dropFirst().first.map(String.init) ?? "."
        if x != "." { status.staged.append(GitFileChange(path: path, code: x, originalPath: original)) }
        if y != "." { status.unstaged.append(GitFileChange(path: path, code: y)) }
    }
}

/// Finds a usable git binary without triggering macOS's "install developer tools" dialog:
/// `/usr/bin/git` is only a stub unless developer tools are installed.
public enum GitLocator {
    public static func find(path: String, developerDir: String?, fileExists: (String) -> Bool) -> String? {
        for dir in path.split(separator: ":") {
            let candidate = "\(dir)/git"
            guard fileExists(candidate) else { continue }
            if candidate == "/usr/bin/git" {
                guard let developerDir, fileExists("\(developerDir)/usr/bin/git") else { continue }
            }
            return candidate
        }
        return nil
    }
}
