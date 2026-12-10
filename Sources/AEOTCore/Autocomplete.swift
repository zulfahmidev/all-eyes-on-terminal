import Foundation

/// One command found by the history search.
public struct HistoryItem: Equatable, Hashable {
    public var command: String
    /// How many times it was run (in that folder, or in all other folders together).
    public var count: Int
    /// For other folders' commands: the folder it was run in most (nil: this folder).
    public var directory: String?
}

/// Commands run per folder, for inline suggestions (most used, then most recent).
public struct CommandHistory: Codable, Equatable {
    public static let maxPerDirectory = 300
    public static let maxDirectories = 200

    struct Entry: Codable, Equatable {
        var command: String
        var count: Int
        var last: TimeInterval
    }

    private var directories: [String: [Entry]] = [:]

    public init() {}

    public func count(in directory: String) -> Int { directories[directory]?.count ?? 0 }

    public mutating func record(_ command: String, directory: String, at time: TimeInterval) {
        let clean = command.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, !clean.contains("\n") else { return }
        var entries = directories[directory] ?? []
        if let i = entries.firstIndex(where: { $0.command == clean }) {
            entries[i].count += 1
            entries[i].last = time
        } else {
            entries.append(Entry(command: clean, count: 1, last: time))
        }
        if entries.count > Self.maxPerDirectory, let weakest = entries.indices.min(by: { Self.rank(entries[$0], below: entries[$1]) }) {
            entries.remove(at: weakest)
        }
        directories[directory] = entries
        if directories.count > Self.maxDirectories,
           let stale = directories.min(by: { ($0.value.map(\.last).max() ?? 0) < ($1.value.map(\.last).max() ?? 0) })?.key {
            directories[stale] = nil
        }
    }

    /// The best command starting with `text` (and longer than it): this folder first,
    /// then every folder.
    public func suggestion(for text: String, directory: String) -> String? {
        guard !text.isEmpty, !text.contains("\n") else { return nil }
        let length = text.utf8.count
        let matches: (Entry) -> Bool = { $0.command.utf8.count > length && $0.command.hasPrefix(text) }
        if let best = directories[directory]?.filter(matches).max(by: Self.rank(_:below:)) {
            return best.command
        }
        var merged: [String: Entry] = [:]
        for entry in directories.values.joined() where matches(entry) {
            var e = merged[entry.command] ?? Entry(command: entry.command, count: 0, last: 0)
            e.count += entry.count
            e.last = max(e.last, entry.last)
            merged[entry.command] = e
        }
        return merged.values.max(by: Self.rank(_:below:))?.command
    }

    /// Ctrl+R: commands containing every word of `query` (any case), this folder's first,
    /// then other folders' (with the folder they were used in most), best ranked first.
    public func search(_ query: String, directory: String, limit: Int = 50) -> (here: [HistoryItem], elsewhere: [HistoryItem]) {
        let words = query.lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
        let matches: (String) -> Bool = { command in
            let lower = command.lowercased()
            return words.allSatisfy { lower.contains($0) }
        }
        let hereEntries = (directories[directory] ?? []).filter { matches($0.command) }
        let here = hereEntries.sorted { Self.rank($1, below: $0) }.prefix(limit)
            .map { HistoryItem(command: $0.command, count: $0.count, directory: nil) }
        let taken = Set(hereEntries.map(\.command))
        var merged: [String: (entry: Entry, directory: String, best: Int)] = [:]
        for (dir, entries) in directories where dir != directory {
            for e in entries where !taken.contains(e.command) && matches(e.command) {
                if var m = merged[e.command] {
                    m.entry.count += e.count
                    m.entry.last = max(m.entry.last, e.last)
                    if e.count > m.best { m.directory = dir; m.best = e.count }
                    merged[e.command] = m
                } else {
                    merged[e.command] = (e, dir, e.count)
                }
            }
        }
        let elsewhere = merged.values.sorted { Self.rank($1.entry, below: $0.entry) }.prefix(limit)
            .map { HistoryItem(command: $0.entry.command, count: $0.entry.count, directory: $0.directory) }
        return (Array(here), Array(elsewhere))
    }

    /// Ordering: more uses first, then more recent.
    private static func rank(_ a: Entry, below b: Entry) -> Bool {
        a.count != b.count ? a.count < b.count : a.last < b.last
    }
}

/// A name inside a folder, for path completion.
public struct PathEntry: Equatable {
    public var name: String
    public var isDirectory: Bool

    public init(name: String, isDirectory: Bool) {
        self.name = name
        self.isDirectory = isDirectory
    }
}

/// Completes the last argument of a command from the files and folders on disk: `cd`
/// (folders only) and file commands like `cat`, `rm`, `ls`, `nano`, `vim`. Commands whose
/// arguments aren't paths (npm scripts, git branches…) get none.
public enum PathCompletion {
    /// Commands that take a folder.
    static let folderCommands: Set<String> = ["cd", "pushd", "rmdir"]
    /// Commands whose arguments are usually not paths.
    static let nonPathCommands: Set<String> = [
        "npm", "yarn", "pnpm", "bun", "npx", "nvm", "brew", "kill", "killall", "pkill", "man", "which", "type",
        "export", "unset", "alias", "unalias", "history", "ssh", "ping", "curl", "wget", "docker", "kubectl",
    ]
    /// git subcommands that take paths.
    static let gitPathSubcommands: Set<String> = ["add", "rm", "mv", "diff", "restore", "blame", "stage", "ls-files"]

    /// `list(dir)` returns the entries inside `dir` (sorted), or nil if not known yet.
    public static func suggestion(for text: String, cwd: String, home: String, list: (String) -> [PathEntry]?) -> String? {
        var words = text.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
        // The argument being typed: the text after the last space (nothing after a space).
        guard words.count >= 2, !text.hasSuffix(" ") else { return nil }
        if words.first == "sudo" { words.removeFirst() }
        guard words.count >= 2, let command = words.first, !nonPathCommands.contains(command) else { return nil }
        if command == "git", !gitPathSubcommands.contains(words[1]) || words.count < 3 { return nil }
        let foldersOnly = folderCommands.contains(command)
        let arg = words.last!
        guard !arg.hasPrefix("-"), !arg.contains(where: { "'\"\\$`*?[]{}|&;<>()=".contains($0) }) else { return nil }
        let slash = arg.lastIndex(of: "/")
        let dirPart = slash.map { String(arg[...$0]) } ?? ""
        let namePrefix = slash.map { String(arg[arg.index(after: $0)...]) } ?? arg
        guard !namePrefix.isEmpty else { return nil }

        let base: String
        if dirPart.isEmpty {
            base = cwd
        } else if dirPart.hasPrefix("~") {
            guard dirPart == "~/" || dirPart.hasPrefix("~/") else { return nil }  // not ~user/
            base = home + String(dirPart.dropFirst())
        } else if dirPart.hasPrefix("/") {
            base = dirPart
        } else {
            base = (cwd as NSString).appendingPathComponent(dirPart)
        }
        let normalized = base.count > 1 && base.hasSuffix("/") ? String(base.dropLast()) : base
        let showHidden = namePrefix.hasPrefix(".")
        guard let entries = list(normalized),
              let match = entries.first(where: { e in
                  (!foldersOnly || e.isDirectory) && (showHidden || !e.name.hasPrefix("."))
                      && e.name.hasPrefix(namePrefix) && e.name.count > namePrefix.count
                      && isPlainName(e.name)
              }) else { return nil }
        // Folders get a "/" so the path can go on (not for cd, which takes the folder itself).
        let suffix = match.isDirectory && !foldersOnly ? "/" : ""
        return String(text.prefix(text.count - arg.count)) + dirPart + match.name + suffix
    }
}

extension PathCompletion {
    /// Names from disk are untrusted (a repo can hold any file name): only names the shell
    /// takes literally and that read as what they are. No spaces or shell characters, no
    /// control characters (a "\r" would end the line and run what follows), no line or
    /// bidi controls (which make a name look different), no "!" (history) or leading "~".
    static func isPlainName(_ name: String) -> Bool {
        guard !name.hasPrefix("~") else { return false }
        return !name.unicodeScalars.contains { s in
            switch s.value {
            case 0x00...0x20, 0x7F...0x9F, 0x2028, 0x2029, 0x200E, 0x200F, 0x202A...0x202E, 0x2066...0x2069: return true
            default: return "'\"\\$`*?[]{}|&;<>()!#".unicodeScalars.contains(s)
            }
        }
    }
}

/// Inline suggestion for the input box: history first, then path completion.
public enum Autocomplete {
    public static func suggestion(for text: String, directory: String, home: String,
                                  history: CommandHistory, list: (String) -> [PathEntry]?) -> String? {
        guard !text.isEmpty, !text.contains("\n") else { return nil }
        return history.suggestion(for: text, directory: directory)
            ?? PathCompletion.suggestion(for: text, cwd: directory, home: home, list: list)
    }
}
