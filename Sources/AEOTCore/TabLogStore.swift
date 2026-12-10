import Foundation

/// The order of a tab's saved blocks and when they were last saved.
public struct TabLogIndex: Codable, Equatable, Sendable {
    public var version = 1
    public var savedAt: Date
    public var keys: [String]

    public init(savedAt: Date, keys: [String]) {
        self.savedAt = savedAt
        self.keys = keys
    }
}

public enum TabLogError: Error {
    case unsafeKey
}

/// Saved tab output: `<root>/<logID>/index.json` plus one `<key>.json` per block.
/// Files are private (they can hold secrets printed by commands); everything read back
/// is untrusted and bounded.
public struct TabLogStore: Sendable {
    public let root: URL
    private static let maxIndexBytes = 1 << 20

    public init(root: URL) {
        self.root = root
    }

    /// Block keys name files: letters, digits and dashes only (no path tricks).
    public static func isSafeKey(_ key: String) -> Bool {
        !key.isEmpty && key.utf8.count <= 64
            && key.unicodeScalars.allSatisfy { ($0.isASCII && CharacterSet.alphanumerics.contains($0)) || $0 == "-" }
    }

    public func folder(_ logID: UUID) -> URL {
        root.appendingPathComponent(logID.uuidString, isDirectory: true)
    }

    public func writeBlock(_ block: SavedBlock, logID: UUID) throws {
        guard Self.isSafeKey(block.key) else { throw TabLogError.unsafeKey }
        try PrivateFile.write(try SavedBlockCodec.encode(block), to: folder(logID).appendingPathComponent("\(block.key).json"))
    }

    /// Writes the index, then removes block files it no longer lists.
    public func replaceIndex(_ index: TabLogIndex, logID: UUID) throws {
        let dir = folder(logID)
        try PrivateFile.write(try JSONEncoder().encode(index), to: dir.appendingPathComponent("index.json"))
        let keep = Set(index.keys.filter(Self.isSafeKey).map { "\($0).json" })
        let fm = FileManager.default
        for name in (try? fm.contentsOfDirectory(atPath: dir.path)) ?? []
        where name.hasSuffix(".json") && name != "index.json" && !keep.contains(name) {
            try? fm.removeItem(at: dir.appendingPathComponent(name))
        }
    }

    /// The saved blocks in order (the newest `SavedBlockLimits.maxBlocks`), skipping any
    /// that are missing or invalid. A missing or invalid index gives nothing.
    public func load(logID: UUID) -> (blocks: [SavedBlock], savedAt: Date?) {
        let dir = folder(logID)
        guard let data = Self.read(dir.appendingPathComponent("index.json"), limit: Self.maxIndexBytes),
              let index = try? JSONDecoder().decode(TabLogIndex.self, from: data), index.version == 1 else { return ([], nil) }
        let keys = index.keys.filter(Self.isSafeKey).suffix(SavedBlockLimits.maxBlocks)
        let blocks = keys.compactMap { key -> SavedBlock? in
            guard let data = Self.read(dir.appendingPathComponent("\(key).json"), limit: SavedBlockLimits.maxFileBytes),
                  let block = SavedBlockCodec.decode(data), block.key == key else { return nil }
            return block
        }
        return (blocks, index.savedAt)
    }

    public func delete(logID: UUID) {
        try? FileManager.default.removeItem(at: folder(logID))
    }

    /// Total size of the files of these tabs (from file attributes; nothing is read).
    public func size(of ids: [UUID]) -> Int64 {
        let fm = FileManager.default
        var total: Int64 = 0
        for id in ids {
            let dir = folder(id)
            for name in (try? fm.contentsOfDirectory(atPath: dir.path)) ?? [] {
                let size = (try? fm.attributesOfItem(atPath: dir.appendingPathComponent(name).path)[.size]) as? NSNumber
                total += size?.int64Value ?? 0
            }
        }
        return total
    }

    /// Removes every folder that isn't the log of one of `keeping`.
    public func removeOrphans(keeping: Set<UUID>) {
        let fm = FileManager.default
        for name in (try? fm.contentsOfDirectory(atPath: root.path)) ?? [] {
            if let id = UUID(uuidString: name), keeping.contains(id), name == id.uuidString { continue }
            try? fm.removeItem(at: root.appendingPathComponent(name))
        }
    }

    /// A regular file's contents, if it is no larger than `limit`.
    private static func read(_ url: URL, limit: Int) -> Data? {
        guard let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
              values.isRegularFile == true, (values.fileSize ?? .max) <= limit else { return nil }
        return try? Data(contentsOf: url)
    }
}
