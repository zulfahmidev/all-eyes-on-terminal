import AppKit
import AEOTCore
import SwiftUI

struct SidebarView: View {
    let store: TabStore
    @State private var renamingTab: UUID?
    @State private var query = ""
    @State private var hoveredTab: UUID?

    var body: some View {
        List(selection: selection) {
            // One flat list (group headers are rows, not sections: a sidebar section header
            // gets a second, system show/hide button), so a drag can carry a tab into or
            // out of a group, or a header can move its group.
            ForEach(shownRows, id: \.row) { item in
                switch item.row {
                case .group(let id):
                    if let group = store.grouping.group(id) { groupHeader(group, count: item.count) }
                case .tab(let id):
                    if let session = store.sessions[id] { tabRow(index: item.index, session: session) }
                }
            }
            .onMove(perform: isSearching ? nil : { store.drop(fromOffsets: $0, toOffset: $1) })
            if isSearching && shownRows.isEmpty {
                Text("No tabs match \u{201C}\(query.trimmingCharacters(in: .whitespaces))\u{201D}.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
        }
        .listStyle(.sidebar)
        // The list never takes keyboard focus: the selected tab stays grey (no accent flash
        // on click) and the input box keeps the caret.
        .background(TableFocusRefuser())
        .safeAreaInset(edge: .top, spacing: 0) {
            VStack(spacing: 0) {
                searchRow
                Divider()
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            if store.savingWorkspace {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Save workspace as").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                    InlineNameField(placeholder: "Workspace name", initial: store.workspaceName.map { "\($0) copy" } ?? "",
                                    onCommit: { name in
                                        let error = AppWorkspaces.saveAs(store, name: name)
                                        if error == nil { store.savingWorkspace = false }
                                        return error
                                    },
                                    onCancel: { store.savingWorkspace = false })
                }
                .padding(10)
            }
        }
        // The supported way to get a double-click on list rows without breaking selection.
        .contextMenu(forSelectionType: UUID.self) { ids in
            if let id = ids.first, let group = store.grouping.group(id) {
                groupMenu(group)
            } else if let id = ids.first, let session = store.sessions[id] {
                Button("Rename Tab") { renamingTab = id }
                moveToGroupMenu(id)
                Divider()
                Button("Close Tab") { store.requestClose(id) }
            }
        } primaryAction: { ids in
            if let id = ids.first, store.sessions[id] != nil { renamingTab = id }
        }
    }

    private var isSearching: Bool { !query.trimmingCharacters(in: .whitespaces).isEmpty }

    private struct ShownRow {
        let row: SidebarRow<UUID>
        /// A tab's position among all tabs (for ⌘1–9).
        var index = 0
        /// A header's number of tabs.
        var count = 0
    }

    /// The sidebar's rows. While searching: only matching tabs, under their (open) groups.
    private var shownRows: [ShownRow] {
        let ids = store.list.ids
        let position = Dictionary(uniqueKeysWithValues: ids.enumerated().map { ($1, $0) })
        let matching = Set(ids.filter { id in
            guard let s = store.sessions[id] else { return false }
            return TabSearch.matches(query, title: s.title, path: s.displayPath, branch: s.branch)
        })
        return store.grouping.rows(ids, expandAll: isSearching).compactMap { row in
            switch row {
            case .tab(let id):
                return matching.contains(id) ? ShownRow(row: row, index: position[id] ?? 0) : nil
            case .group(let g):
                let members = ids.filter { store.grouping.group(of: $0)?.id == g }
                let shown = isSearching ? members.filter(matching.contains).count : members.count
                return shown == 0 ? nil : ShownRow(row: row, count: members.count)
            }
        }
    }

    private func tabRow(index: Int, session: TerminalSession) -> some View {
        Group {
            if renamingTab == session.id {
                InlineNameField(placeholder: session.folderTitle, initial: session.customName ?? "", confirmTitle: "OK",
                                onCommit: { name in
                                    let clean = name.trimmingCharacters(in: .whitespaces)
                                    session.customName = clean.isEmpty ? nil : clean
                                    renamingTab = nil
                                    return nil
                                },
                                onCancel: { renamingTab = nil })
            } else {
                row(index: index, session: session)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .tag(session.id)
        // Hover: a faint rounded background (the selection draws its own) and the pointer.
        .listRowBackground(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Color.primary.opacity(hoveredTab == session.id && store.list.selected != session.id ? 0.04 : 0))
                .padding(.horizontal, 10)
        )
        .onHover { inside in
            if inside { hoveredTab = session.id } else if hoveredTab == session.id { hoveredTab = nil }
        }
        .pointerOnHover()
        #if DEBUG
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("aeot.debug.hoverTab"))) { note in
            if (note.object as? Int) == index { hoveredTab = session.id }
        }
        #endif
    }

    /// Tab menu → Move to Group: a new group, another group, or out of its group.
    @ViewBuilder
    private func moveToGroupMenu(_ tab: UUID) -> some View {
        let current = store.grouping.group(of: tab)?.id
        Menu("Move to Group") {
            Button("New Group") { store.moveToNewGroup(tab) }
            let others = store.grouping.groups.filter { $0.id != current }
            if !others.isEmpty {
                Divider()
                ForEach(others) { group in
                    Button(group.name) { store.move(tab, toGroup: group.id) }
                }
            }
            if current != nil {
                Divider()
                Button("Remove from Group") { store.move(tab, toGroup: nil) }
            }
        }
    }

    /// A group's header: chevron, name and tab count. A click (it is a list row, so the
    /// selection setter sees it) collapses or expands the group; it can be dragged.
    @ViewBuilder
    private func groupHeader(_ group: TabGroup, count: Int) -> some View {
        Group {
            if store.renamingGroup == group.id {
                InlineNameField(placeholder: "Group name", initial: group.name, confirmTitle: "OK",
                                onCommit: { name in
                                    guard store.renameGroup(group.id, to: name) else { return "Enter a name." }
                                    store.renamingGroup = nil
                                    return nil
                                },
                                onCancel: { store.renamingGroup = nil })
                    .padding(.vertical, 2)
                    .padding(.trailing, 4)
            } else {
                let expanded = isSearching || !group.collapsed
                let hidesSelected = !expanded && store.list.selected.map { store.grouping.group(of: $0)?.id == group.id } == true
                HStack(spacing: 5) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .semibold))
                        .rotationEffect(.degrees(expanded ? 90 : 0))
                        .frame(width: 12)
                    Text(group.name)
                        .font(.system(size: 11, weight: .semibold))
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Text("\(count)")
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                    Spacer(minLength: 4)
                    if hidesSelected {
                        Circle().fill(Color.accentColor).frame(width: 6, height: 6)
                            .help("The selected tab is in this group")
                    }
                }
                .foregroundStyle(.secondary)
                .padding(.trailing, 4)
                .frame(height: 20)
                .help(isSearching ? group.name : (group.collapsed ? "Show this group\u{2019}s tabs" : "Hide this group\u{2019}s tabs"))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .padding(.top, 6)
        .tag(group.id)
        .listRowBackground(Color.clear)
        .pointerOnHover()
    }

    /// Right-click on a group's header.
    @ViewBuilder
    private func groupMenu(_ group: TabGroup) -> some View {
        Button(group.collapsed ? "Expand Group" : "Collapse Group") { store.toggleGroup(group.id) }
        Button("Rename Group") { store.renamingGroup = group.id }
        Button("New Tab in Group") { query = ""; store.newTab(inGroup: group.id) }
        Divider()
        let position = store.grouping.groups.firstIndex { $0.id == group.id } ?? 0
        Button("Move Group Up") { store.moveGroup(group.id, by: -1) }.disabled(position == 0)
        Button("Move Group Down") { store.moveGroup(group.id, by: 1) }
            .disabled(position == store.grouping.groups.count - 1)
        Divider()
        Button("Ungroup") { store.ungroup(group.id) }
    }

    /// Search field and the new-tab button, as tall as the terminal header and the panel's icons.
    private var searchRow: some View {
        HStack(spacing: 6) {
            HStack(spacing: 5) {
                Image(systemName: "magnifyingglass").font(.system(size: 11)).foregroundStyle(.secondary)
                TextField("Search tabs", text: $query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .onExitCommand { query = "" }
                if !query.isEmpty {
                    Button { query = "" } label: {
                        Image(systemName: "xmark.circle.fill").font(.system(size: 11)).frame(width: 20, height: 20).contentShape(Rectangle())
                    }
                        .buttonStyle(.hoverPlain)
                        .foregroundStyle(.tertiary)
                        .help("Clear the search")
                }
            }
            .padding(.horizontal, 7)
            .frame(height: 24)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.primary.opacity(0.06)))
            Button { query = ""; store.newTab() } label: {
                Image(systemName: "plus").font(.system(size: 13, weight: .medium)).frame(width: 28, height: 28).contentShape(Rectangle())
            }
            .buttonStyle(.hoverPlain)
            .foregroundStyle(.secondary)
            .help("New tab (\u{2318}T)")
        }
        .padding(.horizontal, 10)
        .frame(height: PaneHeader.height)
    }

    private var selection: Binding<UUID?> {
        // A click on a group's header arrives as its id: it toggles the group, and the
        // selection stays on the tab.
        Binding(get: { store.list.selected }, set: { id in
            guard let id else { return }
            if store.sessions[id] != nil {
                store.select(id)
            } else if store.grouping.group(id) != nil, !isSearching, store.renamingGroup != id {
                withAnimation(.easeOut(duration: 0.15)) { store.toggleGroup(id) }
            }
        })
    }

    /// Warp-style row: path on the first line, git branch on the second.
    private func row(index: Int, session: TerminalSession) -> some View {
        HStack(alignment: .center, spacing: 9) {
            PromptGlyph()
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 1) {
                Text(session.hasCustomName || session.displayPath.isEmpty ? session.title : session.displayPath)
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.head)
                if let branch = session.branch {
                    HStack(spacing: 3) {
                        Image(systemName: "arrow.triangle.branch").font(.system(size: 8))
                        Text(branch).lineLimit(1).truncationMode(.middle)
                    }
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 4)
            if index < 9 {
                Text("⌘\(index + 1)")
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.vertical, 3)
    }
}

/// Finds the List's table next to it and makes it refuse first responder (clicks still select).
private struct TableFocusRefuser: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async { [weak view] in Self.apply(near: view) }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async { [weak nsView] in Self.apply(near: nsView) }
    }

    private static func apply(near view: NSView?) {
        var level = view?.superview
        while let container = level {
            if let table = firstTable(in: container) {
                table.refusesFirstResponder = true
                return
            }
            level = container.superview
        }
    }

    private static func firstTable(in view: NSView) -> NSTableView? {
        if let table = view as? NSTableView { return table }
        for sub in view.subviews { if let t = firstTable(in: sub) { return t } }
        return nil
    }
}

/// A ">_" prompt mark on a small rounded tile, drawn so it stays crisp at small sizes.
private struct PromptGlyph: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        HStack(alignment: .bottom, spacing: 1.5) {
            Image(systemName: "chevron.right")
                .font(.system(size: 9, weight: .bold))
            Rectangle()
                .frame(width: 6, height: 1.6)
                .padding(.bottom, 1)
        }
        .frame(width: 24, height: 24)
        // A translucent white tile behind the mark (grey in the light theme).
        .background(RoundedRectangle(cornerRadius: 6, style: .continuous)
            .fill(colorScheme == .dark ? Color.white.opacity(0.1) : Color.black.opacity(0.06)))
    }
}
