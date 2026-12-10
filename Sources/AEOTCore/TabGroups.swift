import Foundation

/// A named group of tabs in the sidebar; collapsed groups hide their tabs (they keep running).
public struct TabGroup: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var collapsed: Bool

    public static let maxNameLength = 60

    public init(id: UUID = UUID(), name: String, collapsed: Bool = false) {
        self.id = id
        self.name = name
        self.collapsed = collapsed
    }

    /// The name without control, format (bidi) or line-break characters, trimmed and
    /// capped; nil when nothing is left.
    public static func cleanName(_ raw: String) -> String? {
        let kept = raw.unicodeScalars.filter { scalar in
            switch scalar.properties.generalCategory {
            case .control, .format, .lineSeparator, .paragraphSeparator: false
            default: true
            }
        }
        let clean = String(String.UnicodeScalarView(kept)).trimmingCharacters(in: .whitespaces)
        return clean.isEmpty ? nil : String(clean.prefix(maxNameLength))
    }
}

/// One line of the sidebar: a group's header or a tab.
public enum SidebarRow<ID: Hashable>: Hashable {
    case group(UUID)
    case tab(ID)
}

/// Which tab is in which group. Tabs not in a group come first, then each group's tabs, in
/// group order; inside a section tabs keep their relative order. Holds only IDs.
public struct TabGrouping<ID: Hashable> {
    public private(set) var groups: [TabGroup] = []
    public private(set) var membership: [ID: UUID] = [:]

    public struct Section: Equatable {
        /// nil: the tabs outside any group.
        public var group: TabGroup?
        public var ids: [ID]

        public init(group: TabGroup?, ids: [ID]) {
            self.group = group
            self.ids = ids
        }
    }

    public init() {}

    public func group(_ id: UUID) -> TabGroup? {
        groups.first { $0.id == id }
    }

    public func group(of tab: ID) -> TabGroup? {
        membership[tab].flatMap(group)
    }

    /// The tab sits in a collapsed group.
    public func isHidden(_ tab: ID) -> Bool {
        group(of: tab)?.collapsed ?? false
    }

    /// A new group (named "Group N" unless a name is given) holding `tab`, placed last.
    @discardableResult
    public mutating func newGroup(named name: String? = nil, with tab: ID) -> UUID {
        let group = TabGroup(name: name.flatMap(TabGroup.cleanName) ?? nextDefaultName())
        groups.append(group)
        assign(tab, to: group.id)
        return group.id
    }

    /// Moves a tab into a group, or out of every group with nil. Unknown groups are ignored.
    public mutating func assign(_ tab: ID, to groupID: UUID?) {
        if let groupID {
            guard group(groupID) != nil else { return }
            membership[tab] = groupID
        } else {
            membership[tab] = nil
        }
        prune()
    }

    /// A closed tab leaves its group; a group left empty goes away.
    public mutating func remove(_ tab: ID) {
        membership[tab] = nil
        prune()
    }

    /// false when the name is blank after cleaning (nothing changes).
    @discardableResult
    public mutating func rename(_ groupID: UUID, to name: String) -> Bool {
        guard let i = index(groupID), let clean = TabGroup.cleanName(name) else { return false }
        groups[i].name = clean
        return true
    }

    public mutating func setCollapsed(_ groupID: UUID, _ collapsed: Bool) {
        if let i = index(groupID) { groups[i].collapsed = collapsed }
    }

    /// Ends a group; its tabs stay open, outside any group.
    public mutating func ungroup(_ groupID: UUID) {
        membership = membership.filter { $0.value != groupID }
        groups.removeAll { $0.id == groupID }
    }

    /// Moves a group up (negative) or down among the groups, stopping at the ends.
    public mutating func moveGroup(_ groupID: UUID, by delta: Int) {
        guard let from = index(groupID) else { return }
        let to = min(max(from + delta, 0), groups.count - 1)
        guard to != from else { return }
        groups.insert(groups.remove(at: from), at: to)
    }

    /// `ids` in sidebar order.
    public func ordered(_ ids: [ID]) -> [ID] {
        sections(ids).flatMap(\.ids)
    }

    /// The sidebar's sections: tabs outside a group (if any), then each group with tabs.
    public func sections(_ ids: [ID]) -> [Section] {
        var result: [Section] = []
        let loose = ids.filter { group(of: $0) == nil }
        if !loose.isEmpty { result.append(Section(group: nil, ids: loose)) }
        for group in groups {
            let members = ids.filter { membership[$0] == group.id }
            if !members.isEmpty { result.append(Section(group: group, ids: members)) }
        }
        return result
    }

    /// The sidebar as one list: tabs outside a group, then each group's header followed by
    /// its tabs (none while it is collapsed, unless `expandAll`, as when searching).
    public func rows(_ ids: [ID], expandAll: Bool = false) -> [SidebarRow<ID>] {
        sections(ids).flatMap { section -> [SidebarRow<ID>] in
            guard let group = section.group else { return section.ids.map { .tab($0) } }
            return [.group(group.id)] + (group.collapsed && !expandAll ? [] : section.ids.map { .tab($0) })
        }
    }

    /// A drag in the sidebar (List offsets into `rows(ids)`); returns the new tab order.
    /// A tab joins the group whose header ends up above it (none above: no group) and that
    /// group opens. A header moves its whole group among the groups.
    public mutating func drop(_ ids: [ID], fromOffsets source: IndexSet, toOffset destination: Int) -> [ID] {
        let rows = rows(ids)
        let source = source.filteredIndexSet { rows.indices.contains($0) }
        guard !source.isEmpty else { return ordered(ids) }
        let destination = min(max(destination, 0), rows.count)

        if let headerIndex = source.first(where: { if case .group = rows[$0] { true } else { false } }),
           case .group(let moving) = rows[headerIndex] {
            let above = rows[..<destination].filter { if case .group(let g) = $0 { g != moving } else { false } }.count
            if let from = index(moving) {
                let group = groups.remove(at: from)
                groups.insert(group, at: min(above, groups.count))
            }
            return ordered(ids)
        }

        var moved = rows
        let picked = source.sorted().map { rows[$0] }
        for i in source.sorted(by: >) { moved.remove(at: i) }
        let insertAt = destination - source.filter { $0 < destination }.count
        moved.insert(contentsOf: picked, at: max(0, min(insertAt, moved.count)))

        var current: UUID?
        var loose: [ID] = []
        var members: [UUID: [ID]] = [:]
        let pickedTabs = Set(picked.compactMap { if case .tab(let t) = $0 { t } else { nil } })
        for row in moved {
            switch row {
            case .group(let g):
                current = g
                // A collapsed group's tabs aren't rows: they stay first in their group.
                if self.group(g)?.collapsed == true { members[g, default: []] += ids.filter { membership[$0] == g } }
            case .tab(let t):
                if let current {
                    members[current, default: []].append(t)
                    membership[t] = current
                    if pickedTabs.contains(t) { setCollapsed(current, false) }
                } else {
                    loose.append(t)
                    membership[t] = nil
                }
            }
        }
        prune()
        return loose + groups.flatMap { members[$0.id] ?? [] }
    }

    // MARK: - Saving

    /// What to save: the groups that have tabs, and each tab's group (aligned with `ids`).
    public func saved(_ ids: [ID]) -> (groups: [TabGroup], tabGroups: [UUID?]) {
        (sections(ids).compactMap(\.group), ids.map { group(of: $0)?.id })
    }

    /// Groups read back from a file (untrusted): repeated ids, groups without tabs and
    /// unknown references are dropped, and names are cleaned.
    public static func restored(ids: [ID], tabGroups: [UUID?], groups saved: [TabGroup]?) -> TabGrouping {
        var result = TabGrouping()
        var seen = Set<UUID>()
        for var group in saved ?? [] where seen.insert(group.id).inserted {
            group.name = TabGroup.cleanName(group.name) ?? "Group"
            result.groups.append(group)
        }
        for (tab, groupID) in zip(ids, tabGroups) {
            if let groupID, seen.contains(groupID) { result.membership[tab] = groupID }
        }
        result.prune()
        return result
    }

    // MARK: - Private

    private func index(_ groupID: UUID) -> Int? {
        groups.firstIndex { $0.id == groupID }
    }

    private mutating func prune() {
        let used = Set(membership.values)
        groups.removeAll { !used.contains($0.id) }
    }

    private func nextDefaultName() -> String {
        let taken = Set(groups.map(\.name))
        var n = 1
        while taken.contains("Group \(n)") { n += 1 }
        return "Group \(n)"
    }
}
