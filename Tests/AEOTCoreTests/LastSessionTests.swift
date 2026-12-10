import Foundation
import Testing
@testable import AEOTCore

private func tempFile() -> URL {
    FileManager.default.temporaryDirectory.appendingPathComponent("aeot-ls-\(UUID().uuidString)/lastsession.json")
}

private let sample = LastSession(windows: [
    LastSession.Window(workspaceID: UUID(), tabs: [WorkspaceTab(directory: "/a", logID: UUID())], selectedIndex: 0),
    LastSession.Window(workspaceID: nil, tabs: [WorkspaceTab(directory: "/b", name: "B", logID: UUID()), WorkspaceTab(directory: "/c")],
                       selectedIndex: 1),
])

@Test func lastSessionRoundTripAndPrivate() throws {
    let url = tempFile()
    let store = LastSessionStore(fileURL: url)
    try store.save(sample)
    #expect(store.load() == sample)
    let mode = (try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? NSNumber)?.intValue
    #expect(mode == 0o600)
    store.clear()
    #expect(store.load() == nil)
}

@Test func invalidLastSessionIsNil() throws {
    let url = tempFile()
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data("nope".utf8).write(to: url)
    #expect(LastSessionStore(fileURL: url).load() == nil)
    try Data(#"{"version":2,"windows":[]}"#.utf8).write(to: url)
    #expect(LastSessionStore(fileURL: url).load() == nil)
}

@Test func referencesCoverWorkspacesAndSession() throws {
    let a = UUID(), b = UUID()
    let ws = Workspace(id: UUID(), name: "W", tabs: [WorkspaceTab(directory: "/w", logID: a), WorkspaceTab(directory: "/x")],
                       selectedIndex: nil, createdAt: Date(), updatedAt: Date())
    let ids = TabLogReferences.ids(workspaces: [ws], session: sample)
    let sessionIDs = sample.windows.flatMap(\.tabs).compactMap(\.logID)
    #expect(ids == Set([a] + sessionIDs))
    #expect(!ids.contains(b))
    #expect(TabLogReferences.ids(workspaces: [], session: nil).isEmpty)
}

@Test func lastSessionIgnoresOversizeAndLinkedFiles() throws {
    let url = tempFile()
    let dir = url.deletingLastPathComponent()
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    // Valid JSON padded past the limit.
    var big = try JSONEncoder().encode(sample)
    big.append(Data(repeating: 0x20, count: LastSessionStore.maxBytes))
    try big.write(to: url)
    #expect(LastSessionStore(fileURL: url).load() == nil)
    // A symlink to a valid session elsewhere.
    try FileManager.default.removeItem(at: url)
    let real = dir.appendingPathComponent("real.json")
    try JSONEncoder().encode(sample).write(to: real)
    try FileManager.default.createSymbolicLink(at: url, withDestinationURL: real)
    #expect(LastSessionStore(fileURL: url).load() == nil)
}
