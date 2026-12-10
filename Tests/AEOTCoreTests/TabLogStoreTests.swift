import Foundation
import Testing
@testable import AEOTCore

private func tempRoot() -> URL {
    FileManager.default.temporaryDirectory.appendingPathComponent("tablogs-\(UUID().uuidString)/tablogs")
}

private func block(_ key: String, _ text: String = "out") -> SavedBlock {
    SavedBlock(key: key, command: "cmd \(key)", directory: "/tmp", duration: 1, exitCode: 0, isFailed: false, stopped: nil,
               hiddenLineCount: 0, lines: [[StyledRun(text: text, fg: .defaultColor, bg: .defaultColor)]])
}

private func mode(_ url: URL) -> Int {
    ((try? FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions]) as? NSNumber)?.intValue ?? -1
}

@Test func writeThenLoadInIndexOrder() throws {
    let store = TabLogStore(root: tempRoot())
    let id = UUID()
    try store.writeBlock(block("b"), logID: id)
    try store.writeBlock(block("a"), logID: id)
    let date = Date(timeIntervalSince1970: 1_000_000)
    try store.replaceIndex(TabLogIndex(savedAt: date, keys: ["a", "b"]), logID: id)
    let loaded = store.load(logID: id)
    #expect(loaded.blocks.map(\.key) == ["a", "b"])
    #expect(loaded.savedAt == date)
}

@Test func replaceIndexDropsUnlistedBlockFiles() throws {
    let root = tempRoot()
    let store = TabLogStore(root: root)
    let id = UUID()
    for k in ["a", "b", "c"] { try store.writeBlock(block(k), logID: id) }
    try store.replaceIndex(TabLogIndex(savedAt: Date(), keys: ["b"]), logID: id)
    let files = try FileManager.default.contentsOfDirectory(atPath: root.appendingPathComponent(id.uuidString).path).sorted()
    #expect(files == ["b.json", "index.json"])
    #expect(store.load(logID: id).blocks.map(\.key) == ["b"])
}

@Test func filesArePrivate() throws {
    let root = tempRoot()
    let store = TabLogStore(root: root)
    let id = UUID()
    try store.writeBlock(block("a"), logID: id)
    let folder = root.appendingPathComponent(id.uuidString)
    #expect(mode(folder.appendingPathComponent("a.json")) == 0o600)
    #expect(mode(folder) == 0o700)
}

@Test func badIndexLoadsNothing() throws {
    let root = tempRoot()
    let store = TabLogStore(root: root)
    let id = UUID()
    try store.writeBlock(block("a"), logID: id)
    try Data("garbage".utf8).write(to: root.appendingPathComponent("\(id.uuidString)/index.json"))
    let loaded = store.load(logID: id)
    #expect(loaded.blocks.isEmpty && loaded.savedAt == nil)
}

@Test func badBlockIsSkipped() throws {
    let root = tempRoot()
    let store = TabLogStore(root: root)
    let id = UUID()
    for k in ["a", "b", "c"] { try store.writeBlock(block(k), logID: id) }
    try store.replaceIndex(TabLogIndex(savedAt: Date(), keys: ["a", "b", "c"]), logID: id)
    try Data("{".utf8).write(to: root.appendingPathComponent("\(id.uuidString)/b.json"))
    #expect(store.load(logID: id).blocks.map(\.key) == ["a", "c"])
}

@Test func rejectsUnsafeKeys() throws {
    let root = tempRoot()
    let store = TabLogStore(root: root)
    let id = UUID()
    #expect(throws: (any Error).self) { try store.writeBlock(block("../x"), logID: id) }
    try store.writeBlock(block("a"), logID: id)
    try store.replaceIndex(TabLogIndex(savedAt: Date(), keys: ["../x", "a"]), logID: id)
    #expect(store.load(logID: id).blocks.map(\.key) == ["a"])
}

@Test func loadKeepsOnlyTheNewestBlocks() throws {
    let store = TabLogStore(root: tempRoot())
    let id = UUID()
    let keys = (0..<(SavedBlockLimits.maxBlocks + 3)).map { "k\($0)" }
    for k in keys.suffix(SavedBlockLimits.maxBlocks + 1) { try store.writeBlock(block(k), logID: id) }
    try store.replaceIndex(TabLogIndex(savedAt: Date(), keys: keys), logID: id)
    let loaded = store.load(logID: id).blocks
    #expect(loaded.count == SavedBlockLimits.maxBlocks)
    #expect(loaded.last?.key == keys.last)
}

@Test func deleteAndSize() throws {
    let root = tempRoot()
    let store = TabLogStore(root: root)
    let a = UUID()
    try store.writeBlock(block("x", String(repeating: "y", count: 500)), logID: a)
    try store.replaceIndex(TabLogIndex(savedAt: Date(), keys: ["x"]), logID: a)
    let folder = root.appendingPathComponent(a.uuidString)
    let expected = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        .map { Int64((try? FileManager.default.attributesOfItem(atPath: folder.appendingPathComponent($0).path)[.size] as? NSNumber)??.int64Value ?? 0) }
        .reduce(0, +)
    #expect(store.size(of: [a]) == expected)
    #expect(store.size(of: [a, UUID()]) == expected)
    store.delete(logID: a)
    #expect(!FileManager.default.fileExists(atPath: folder.path))
    #expect(store.size(of: [a]) == 0)
}

@Test func removeOrphansKeepsReferenced() throws {
    let root = tempRoot()
    let store = TabLogStore(root: root)
    let a = UUID(), b = UUID()
    try store.writeBlock(block("x"), logID: a)
    try store.writeBlock(block("x"), logID: b)
    try FileManager.default.createDirectory(at: root.appendingPathComponent("junk"), withIntermediateDirectories: true)
    store.removeOrphans(keeping: [a])
    #expect(try FileManager.default.contentsOfDirectory(atPath: root.path) == [a.uuidString])
}

@Test func linkedBlockFileIsSkipped() throws {
    let root = tempRoot()
    let store = TabLogStore(root: root)
    let id = UUID()
    try store.writeBlock(block("a"), logID: id)
    try store.writeBlock(block("b"), logID: id)
    try store.replaceIndex(TabLogIndex(savedAt: Date(), keys: ["a", "b"]), logID: id)
    let folder = root.appendingPathComponent(id.uuidString)
    let outside = root.deletingLastPathComponent().appendingPathComponent("outside.json")
    try FileManager.default.moveItem(at: folder.appendingPathComponent("b.json"), to: outside)
    try FileManager.default.createSymbolicLink(at: folder.appendingPathComponent("b.json"), withDestinationURL: outside)
    #expect(store.load(logID: id).blocks.map(\.key) == ["a"])
}
