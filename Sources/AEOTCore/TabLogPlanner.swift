import Foundation

/// A block as the planner sees it.
public struct TabLogEntry: Equatable, Sendable {
    public var key: String
    public var version: Int
    public var isRunning: Bool

    public init(key: String, version: Int, isRunning: Bool) {
        self.key = key
        self.version = version
        self.isRunning = isRunning
    }
}

/// Decides which block files of a tab to (re)write: finished blocks once per version,
/// running blocks at most every `runningInterval` (at once when flushing), and the index
/// when the list of written blocks changes. What it returns counts as written.
public struct TabLogPlanner: Sendable {
    public static let runningInterval: TimeInterval = 10

    private var written: [String: Int] = [:]
    /// When each running block was last written, or first seen if never written.
    private var paceFrom: [String: TimeInterval] = [:]
    private var lastIndex: [String]?
    /// Saved blocks are being loaded: nothing is written until they are known, or the
    /// first index would drop their files.
    private var restoring = false
    private var excluded: Set<String> = []

    public init() {}

    /// Holds all writes until `assumeWritten` says which blocks are on disk.
    public mutating func beginRestore() {
        restoring = true
    }

    /// Blocks already on disk (restored from there): not written again unless they change.
    /// Ends a restore begun with `beginRestore`.
    public mutating func assumeWritten(_ entries: [TabLogEntry]) {
        restoring = false
        for e in entries { written[e.key] = e.version }
        lastIndex = entries.map(\.key)
    }

    /// Blocks that are never written (Save As: they stay with the old workspace's log).
    public mutating func exclude(_ keys: some Sequence<String>) {
        excluded.formUnion(keys)
    }

    public mutating func plan(_ entries: [TabLogEntry], now: TimeInterval, flush: Bool) -> (write: [String], index: [String]?) {
        guard !restoring else { return ([], nil) }
        let entries = entries.filter { !excluded.contains($0.key) }
        var write: [String] = []
        for e in entries where written[e.key] != e.version {
            if !e.isRunning || flush {
                write.append(e.key)
            } else if let since = paceFrom[e.key] {
                if now - since >= Self.runningInterval { write.append(e.key) }
            } else {
                paceFrom[e.key] = now
            }
        }
        let byKey = Dictionary(entries.map { ($0.key, $0.version) }, uniquingKeysWith: { _, last in last })
        for key in write {
            written[key] = byKey[key]
            paceFrom[key] = now
        }
        // Forget blocks that are gone (cleared or dropped at the cap).
        written = written.filter { byKey[$0.key] != nil }
        paceFrom = paceFrom.filter { byKey[$0.key] != nil }
        let index = entries.map(\.key).filter { written[$0] != nil }
        // Nothing saved yet: no folder for an empty tab.
        guard index != lastIndex, !(lastIndex == nil && index.isEmpty) else { return (write, nil) }
        lastIndex = index
        return (write, index)
    }
}
