import Foundation
import Testing
@testable import AEOTCore

private func grouping(_ build: (inout TabGrouping<Int>) -> Void) -> TabGrouping<Int> {
    var g = TabGrouping<Int>()
    build(&g)
    return g
}

@Test func newGroupNamesAreNumberedAndUnique() {
    var g = TabGrouping<Int>()
    let a = g.newGroup(with: 1)
    let b = g.newGroup(with: 2)
    #expect(g.group(a)?.name == "Group 1" && g.group(b)?.name == "Group 2")
    g.assign(1, to: nil)                     // group 1 empties and goes away
    #expect(g.group(a) == nil)
    let c = g.newGroup(with: 3)
    #expect(g.group(c)?.name == "Group 1")
}

@Test func orderPutsUngroupedFirstThenGroupsKeepingRelativeOrder() {
    var g = TabGrouping<Int>()
    let a = g.newGroup(named: "A", with: 2)
    let b = g.newGroup(named: "B", with: 1)
    g.assign(4, to: a)
    #expect(g.ordered([1, 2, 3, 4, 5]) == [3, 5, 2, 4, 1])
    #expect(g.sections([1, 2, 3, 4, 5]) == [
        .init(group: nil, ids: [3, 5]),
        .init(group: g.group(a), ids: [2, 4]),
        .init(group: g.group(b), ids: [1]),
    ])
}

@Test func sectionsOmitEmptyUngroupedSection() {
    let g = grouping { _ = $0.newGroup(named: "A", with: 1) }
    #expect(g.sections([1]).map(\.ids) == [[1]])
    #expect(TabGrouping<Int>().sections([]) == [])
}

@Test func assignToUnknownGroupIsIgnored() {
    var g = TabGrouping<Int>()
    g.assign(1, to: UUID())
    #expect(g.group(of: 1) == nil && g.groups.isEmpty)
}

@Test func ungroupAndRemoveDropGroups() {
    var g = TabGrouping<Int>()
    let a = g.newGroup(named: "A", with: 1)
    g.assign(2, to: a)
    g.remove(1)
    #expect(g.group(a) != nil)
    g.ungroup(a)
    #expect(g.groups.isEmpty && g.group(of: 2) == nil)
}

@Test func collapseHidesTabsAndRenameCleansName() {
    var g = TabGrouping<Int>()
    let a = g.newGroup(named: "A", with: 1)
    g.setCollapsed(a, true)
    #expect(g.isHidden(1) && !g.isHidden(2))
    #expect(g.rename(a, to: "  Backend\u{1b}[31m\n ") && g.group(a)?.name == "Backend[31m")
    #expect(!g.rename(a, to: "   ") && g.group(a)?.name == "Backend[31m")
    #expect(g.rename(a, to: String(repeating: "x", count: 500)) && g.group(a)?.name.count == TabGroup.maxNameLength)
}

@Test func bidiControlsAreStrippedFromNames() {
    #expect(TabGroup.cleanName("a\u{202E}b\u{2066}c") == "abc")
    #expect(TabGroup.cleanName("\u{200F}") == nil)
}

@Test func moveGroupChangesOrderWithinBounds() {
    var g = TabGrouping<Int>()
    let a = g.newGroup(named: "A", with: 1)
    let b = g.newGroup(named: "B", with: 2)
    g.moveGroup(b, by: -1)
    #expect(g.groups.map(\.id) == [b, a])
    g.moveGroup(b, by: -5)
    #expect(g.groups.map(\.id) == [b, a])
    g.moveGroup(b, by: 1)
    #expect(g.groups.map(\.id) == [a, b])
}

/// Tabs 1 (loose), A: 2 3, B: 4.
private func sample() -> (TabGrouping<Int>, UUID, UUID) {
    var g = TabGrouping<Int>()
    let a = g.newGroup(named: "A", with: 2)
    g.assign(3, to: a)
    let b = g.newGroup(named: "B", with: 4)
    return (g, a, b)
}

@Test func rowsListHeadersAndHideCollapsedTabs() {
    var (g, a, b) = sample()
    #expect(g.rows([1, 2, 3, 4]) == [.tab(1), .group(a), .tab(2), .tab(3), .group(b), .tab(4)])
    g.setCollapsed(a, true)
    #expect(g.rows([1, 2, 3, 4]) == [.tab(1), .group(a), .group(b), .tab(4)])
    #expect(g.rows([1, 2, 3, 4], expandAll: true).count == 6)
}

@Test func dragTabIntoAnotherGroup() {
    var (g, _, b) = sample()
    // rows: 0 tab1, 1 A, 2 tab2, 3 tab3, 4 B, 5 tab4 — drag tab2 below tab4.
    #expect(g.drop([1, 2, 3, 4], fromOffsets: [2], toOffset: 6) == [1, 3, 4, 2])
    #expect(g.group(of: 2)?.id == b)
}

@Test func dragTabAboveFirstHeaderLeavesItsGroup() {
    var (g, a, _) = sample()
    #expect(g.drop([1, 2, 3, 4], fromOffsets: [3], toOffset: 0) == [3, 1, 2, 4])
    #expect(g.group(of: 3) == nil && g.group(of: 2)?.id == a)
    // The last tab of B leaves too: B goes away.
    #expect(g.drop([3, 1, 2, 4], fromOffsets: [5], toOffset: 2) == [3, 1, 4, 2])
    #expect(g.groups.map(\.name) == ["A"])
}

@Test func dragLooseTabIntoGroupWhenNoLooseTabsRemain() {
    var (g, a, _) = sample()
    #expect(g.drop([1, 2, 3, 4], fromOffsets: [0], toOffset: 2) == [1, 2, 3, 4])
    #expect(g.group(of: 1)?.id == a)
    #expect(g.rows([1, 2, 3, 4]).first == .group(a))
}

@Test func dropOnCollapsedGroupOpensItAndKeepsItsTabs() {
    var (g, a, _) = sample()
    g.setCollapsed(a, true)
    // rows: 0 tab1, 1 A(collapsed), 2 B, 3 tab4 — drag tab4 just below A's header.
    #expect(g.drop([1, 2, 3, 4], fromOffsets: [3], toOffset: 2) == [1, 2, 3, 4])
    #expect(g.group(of: 4)?.id == a && g.group(a)?.collapsed == false && g.groups.count == 1)
}

@Test func dragHeaderMovesTheWholeGroup() {
    var (g, a, b) = sample()
    // Drag B's header (row 4) above A's header (row 1).
    #expect(g.drop([1, 2, 3, 4], fromOffsets: [4], toOffset: 1) == [1, 4, 2, 3])
    #expect(g.groups.map(\.id) == [b, a])
    // Drag B's header (now row 1) to the very end.
    #expect(g.drop([1, 4, 2, 3], fromOffsets: [1], toOffset: 6) == [1, 2, 3, 4])
    #expect(g.groups.map(\.id) == [a, b])
    // Dropped among the loose tabs: it becomes the first group.
    #expect(g.drop([1, 2, 3, 4], fromOffsets: [4], toOffset: 0) == [1, 4, 2, 3])
    #expect(g.groups.map(\.id) == [b, a])
}

@Test func dragReordersInsideAGroupAndIgnoresBadOffsets() {
    var (g, a, _) = sample()
    #expect(g.drop([1, 2, 3, 4], fromOffsets: [2], toOffset: 4) == [1, 3, 2, 4])
    #expect(g.group(of: 2)?.id == a)
    #expect(g.drop([1, 3, 2, 4], fromOffsets: [42], toOffset: 0) == [1, 3, 2, 4])
}

@Test func savedFormRoundTrips() {
    var g = TabGrouping<Int>()
    let a = g.newGroup(named: "A", with: 2)
    g.setCollapsed(a, true)
    let saved = g.saved([1, 2])
    #expect(saved.tabGroups == [nil, a])
    let back = TabGrouping<Int>.restored(ids: [10, 20], tabGroups: saved.tabGroups, groups: saved.groups)
    #expect(back.group(of: 20)?.name == "A" && back.group(of: 20)?.collapsed == true && back.group(of: 10) == nil)
}

@Test func restoreToleratesHostileOrBrokenFiles() {
    let a = UUID(), b = UUID(), unused = UUID()
    let groups = [
        TabGroup(id: a, name: "\u{202E}\u{1b}", collapsed: false),   // nothing printable left
        TabGroup(id: a, name: "dup", collapsed: true),                // repeated id
        TabGroup(id: b, name: "B", collapsed: false),
        TabGroup(id: unused, name: "no tabs", collapsed: false),
    ]
    let g = TabGrouping<Int>.restored(ids: [1, 2, 3], tabGroups: [a, UUID(), b, b], groups: groups)
    #expect(g.groups.map(\.id) == [a, b])
    #expect(g.group(a)?.name == "Group" && g.group(a)?.collapsed == false)
    #expect(g.group(of: 2) == nil && g.group(of: 3)?.id == b)
    #expect(TabGrouping<Int>.restored(ids: [1], tabGroups: [a], groups: nil).groups.isEmpty)
}

@Test func selectNextSkipsHiddenTabs() {
    var l = TabList<Int>(); [1, 2, 3, 4].forEach { l.append($0) }; l.select(1)
    l.selectNext(skipping: { $0 == 2 || $0 == 3 })
    #expect(l.selected == 4)
    l.selectPrevious(skipping: { $0 == 2 || $0 == 3 })
    #expect(l.selected == 1)
    l.selectNext(skipping: { _ in true })     // all hidden: plain step
    #expect(l.selected == 2)
}

@Test func reorderAcceptsOnlyPermutations() {
    var l = TabList<Int>(); [1, 2, 3].forEach { l.append($0) }
    l.reorder([3, 1, 2]); #expect(l.ids == [3, 1, 2])
    l.reorder([3, 1]); #expect(l.ids == [3, 1, 2])
    l.reorder([3, 1, 9]); #expect(l.ids == [3, 1, 2])
}

@Test func workspaceGroupsDecodeFromOldFilesAndCollapseIsNotAnEdit() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    var clock = Date(timeIntervalSince1970: 0)
    let store = WorkspaceStore(fileURL: dir.appendingPathComponent("ws.json"), now: { clock })
    let gid = UUID()
    let ws = try store.create(name: "W", tabs: [WorkspaceTab(directory: "/a", group: gid)],
                              groups: [TabGroup(id: gid, name: "G", collapsed: false)], selectedIndex: 0)
    clock = Date(timeIntervalSince1970: 100)
    store.update(ws.id, tabs: ws.tabs, groups: [TabGroup(id: gid, name: "G", collapsed: true)], selectedIndex: 0)
    #expect(store.workspace(ws.id)?.updatedAt == Date(timeIntervalSince1970: 0))
    #expect(store.workspace(ws.id)?.groups?.first?.collapsed == true)
    store.update(ws.id, tabs: ws.tabs, groups: [TabGroup(id: gid, name: "H", collapsed: true)], selectedIndex: 0)
    #expect(store.workspace(ws.id)?.updatedAt == Date(timeIntervalSince1970: 100))
    // Reopened from disk, groups survive; a file without them still loads.
    #expect(WorkspaceStore(fileURL: dir.appendingPathComponent("ws.json")).workspace(ws.id)?.tabs.first?.group == gid)
    let old = #"{"version":1,"workspaces":[{"id":"\#(UUID().uuidString)","name":"Old","tabs":[{"directory":"/x"}],"createdAt":0,"updatedAt":0}]}"#
    try old.write(to: dir.appendingPathComponent("old.json"), atomically: true, encoding: .utf8)
    let oldStore = WorkspaceStore(fileURL: dir.appendingPathComponent("old.json"))
    #expect(oldStore.workspaces.first?.groups == nil && oldStore.workspaces.first?.tabs.first?.group == nil)
}
