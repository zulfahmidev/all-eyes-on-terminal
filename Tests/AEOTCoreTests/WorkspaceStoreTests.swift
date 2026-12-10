import Foundation
import Testing
@testable import AEOTCore

private func tempFile() -> URL {
    FileManager.default.temporaryDirectory.appendingPathComponent("aeot-ws-\(UUID().uuidString)/workspaces.json")
}
private let tabs = [WorkspaceTab(directory: "/a"), WorkspaceTab(directory: "/b")]

@Test func createPersistsAndReloads() throws {
    let url = tempFile()
    let s = WorkspaceStore(fileURL: url)
    let ws = try s.create(name: "Harian API", tabs: tabs, selectedIndex: 1)
    let again = WorkspaceStore(fileURL: url)
    #expect(again.workspaces == [ws])
    #expect(again.workspaces[0].tabs.map(\.directory) == ["/a", "/b"] && again.workspaces[0].selectedIndex == 1)
}
@Test func updateChangesTabsAndTimestamp() throws {
    var clock = Date(timeIntervalSince1970: 100)
    let s = WorkspaceStore(fileURL: tempFile(), now: { clock })
    let ws = try s.create(name: "A", tabs: tabs, selectedIndex: 0)
    clock = Date(timeIntervalSince1970: 200)
    s.update(ws.id, tabs: [WorkspaceTab(directory: "/c")], selectedIndex: 0)
    let got = try #require(s.workspace(ws.id))
    #expect(got.tabs.map(\.directory) == ["/c"] && got.updatedAt == clock && got.createdAt == Date(timeIntervalSince1970: 100))
}
@Test func renameAndDelete() throws {
    let s = WorkspaceStore(fileURL: tempFile())
    let ws = try s.create(name: "A", tabs: tabs, selectedIndex: nil)
    try s.rename(ws.id, to: "  B  ")
    #expect(s.workspace(ws.id)?.name == "B")
    s.delete(ws.id)
    #expect(s.workspaces.isEmpty)
}
@Test func rejectsDuplicateAndBlankNames() throws {
    let s = WorkspaceStore(fileURL: tempFile())
    let a = try s.create(name: "Alpha", tabs: tabs, selectedIndex: nil)
    _ = try s.create(name: "Beta", tabs: tabs, selectedIndex: nil)
    #expect(throws: WorkspaceError.nameTaken) { try s.create(name: " alpha ", tabs: tabs, selectedIndex: nil) }
    #expect(throws: WorkspaceError.blankName) { try s.create(name: "   ", tabs: tabs, selectedIndex: nil) }
    #expect(throws: WorkspaceError.nameTaken) { try s.rename(a.id, to: "BETA") }
    #expect(throws: WorkspaceError.blankName) { try s.rename(a.id, to: "") }
    try s.rename(a.id, to: "alpha")   // same workspace, different case: allowed
    #expect(s.workspace(a.id)?.name == "alpha")
}
@Test func duplicateNamesAreUnique() throws {
    let s = WorkspaceStore(fileURL: tempFile())
    let a = try s.create(name: "A", tabs: tabs, selectedIndex: 1)
    let c1 = try #require(s.duplicate(a.id))
    let c2 = try #require(s.duplicate(a.id))
    #expect(c1.name == "A copy" && c2.name == "A copy 2")
    #expect(c1.id != a.id && c1.tabs == a.tabs && c1.selectedIndex == 1)
}
@Test func sortedByNameCaseInsensitive() throws {
    let s = WorkspaceStore(fileURL: tempFile())
    _ = try s.create(name: "beta", tabs: tabs, selectedIndex: nil)
    _ = try s.create(name: "Alpha", tabs: tabs, selectedIndex: nil)
    #expect(s.workspaces.map(\.name) == ["Alpha", "beta"])
}
@Test func corruptFileLoadsEmptyAndIsKept() throws {
    let url = tempFile()
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try "{ not json".write(to: url, atomically: true, encoding: .utf8)
    let s = WorkspaceStore(fileURL: url)
    #expect(s.workspaces.isEmpty)
    #expect(try String(contentsOf: url, encoding: .utf8) == "{ not json")
}
@Test func missingFileLoadsEmpty() { #expect(WorkspaceStore(fileURL: tempFile()).workspaces.isEmpty) }
@Test func ignoresUnknownFields() throws {
    let url = tempFile()
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    let json = """
    {"version":1,"future":true,"workspaces":[{"id":"\(UUID().uuidString)","name":"X","tabs":[{"directory":"/a","env":{"K":"V"}}],"createdAt":0,"updatedAt":0}]}
    """
    try json.write(to: url, atomically: true, encoding: .utf8)
    let s = WorkspaceStore(fileURL: url)
    #expect(s.workspaces.map(\.name) == ["X"] && s.workspaces[0].tabs.map(\.directory) == ["/a"] && s.workspaces[0].selectedIndex == nil)
}
@Test func missingDirectoryFallsBackToHome() {
    let t = WorkspaceTab(directory: "/gone")
    #expect(t.resolvedDirectory(home: "/Users/z", fileExists: { _ in false }) == "/Users/z")
    #expect(t.resolvedDirectory(home: "/Users/z", fileExists: { _ in true }) == "/gone")
}

@Test func workspaceTabsCarryNameAndEnvironment() throws {
    let url = tempFile()
    let envID = UUID()
    let tab = WorkspaceTab(directory: "/a", name: "API",
                           environment: TabEnvironment(inheritsFrom: envID, variables: [EnvVariable(name: "X", values: ["1", "2"], selectedIndex: 1)]))
    _ = try WorkspaceStore(fileURL: url).create(name: "W", tabs: [tab], selectedIndex: 0)
    let back = WorkspaceStore(fileURL: url).workspaces[0].tabs[0]
    #expect(back == tab)
}
@Test func oldWorkspaceTabsDecode() throws {
    let url = tempFile()
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try """
    {"version":1,"workspaces":[{"id":"\(UUID().uuidString)","name":"Old","tabs":[{"directory":"/a"}],"createdAt":0,"updatedAt":0}]}
    """.write(to: url, atomically: true, encoding: .utf8)
    let tab = WorkspaceStore(fileURL: url).workspaces[0].tabs[0]
    #expect(tab.directory == "/a" && tab.name == nil && tab.environment == nil)
}

@Test func workspaceFileIsPrivate() throws {
    let url = tempFile()
    _ = try WorkspaceStore(fileURL: url).create(name: "W", tabs: tabs, selectedIndex: nil)
    let perms = try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? NSNumber
    #expect(perms?.intValue == 0o600)
}

@Test func tabNotesRoundTripAndOldFilesHaveNone() throws {
    let tab = WorkspaceTab(directory: "/w", note: "staging uses replica 2\n- run gulp")
    let data = try JSONEncoder().encode(tab)
    #expect(try JSONDecoder().decode(WorkspaceTab.self, from: data).note == "staging uses replica 2\n- run gulp")
    let old = #"{"directory":"/w","name":"api"}"#
    #expect(try JSONDecoder().decode(WorkspaceTab.self, from: Data(old.utf8)).note == nil)
}

@Test func oldWorkspaceFileWithoutLogIDLoads() throws {
    let url = tempFile()
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    let old = """
    {"version":1,"workspaces":[{"id":"\(UUID().uuidString)","name":"Old","tabs":[{"directory":"/a"}],
    "createdAt":0,"updatedAt":0}]}
    """
    try Data(old.utf8).write(to: url)
    let s = WorkspaceStore(fileURL: url)
    let ws = try #require(s.workspaces.first)
    #expect(ws.tabs.first?.logID == nil)
    let id = UUID()
    s.update(ws.id, tabs: [WorkspaceTab(directory: "/a", logID: id)], selectedIndex: 0)
    #expect(WorkspaceStore(fileURL: url).workspaces.first?.tabs.first?.logID == id)
}

@Test func duplicateDoesNotTakeSavedOutput() throws {
    // A copy starts without output: its tabs get log ids of their own when opened.
    let s = WorkspaceStore(fileURL: tempFile())
    let x = UUID()
    let a = try s.create(name: "A", tabs: [WorkspaceTab(directory: "/a", logID: x), WorkspaceTab(directory: "/b")], selectedIndex: 0)
    let copy = try #require(s.duplicate(a.id))
    #expect(copy.tabs.map(\.logID) == [nil, nil])
    #expect(s.workspace(a.id)?.tabs.map(\.logID) == [x, nil])
}

@Test func logIDOnlyChangeKeepsEditedDate() throws {
    var clock = Date(timeIntervalSince1970: 100)
    let s = WorkspaceStore(fileURL: tempFile(), now: { clock })
    let ws = try s.create(name: "A", tabs: [WorkspaceTab(directory: "/a")], selectedIndex: 0)
    clock = Date(timeIntervalSince1970: 200)
    s.update(ws.id, tabs: [WorkspaceTab(directory: "/a", logID: UUID())], selectedIndex: 0)
    #expect(s.workspace(ws.id)?.updatedAt == Date(timeIntervalSince1970: 100))
    #expect(s.workspace(ws.id)?.tabs.first?.logID != nil)
    s.update(ws.id, tabs: [WorkspaceTab(directory: "/b")], selectedIndex: 0)
    #expect(s.workspace(ws.id)?.updatedAt == clock)
}
