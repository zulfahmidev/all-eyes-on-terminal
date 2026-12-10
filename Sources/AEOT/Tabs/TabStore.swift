import AppKit
import AEOTCore
import Observation

/// The tabs of one window. Each tab is a running `TerminalSession`.
@MainActor
@Observable
final class TabStore {
    private(set) var list = TabList<UUID>()
    /// Sidebar groups; `list.ids` always follows their order (loose tabs first).
    private(set) var grouping = TabGrouping<UUID>()
    /// The group whose name is being edited inline in the sidebar.
    var renamingGroup: UUID?
    private(set) var sessions: [UUID: TerminalSession] = [:]
    @ObservationIgnored weak var window: NSWindow? {
        didSet { observeKeyWindow() }
    }
    /// The saved workspace this window was opened from or saved as.
    private(set) var workspaceID: UUID?
    private(set) var workspaceName: String?
    /// Shows the inline "Save workspace as" field in this window's sidebar.
    var savingWorkspace = false
    /// What waits for the inline "replace this window's tabs?" confirmation.
    var pendingReplace: PendingReplace?
    var runningCount: Int { sessions.values.filter(\.hasRunningProcess).count }
    /// The most recently focused AEOT window's store (used by Settings, which is itself key).
    @ObservationIgnored private(set) static weak var lastActive: TabStore?
    @ObservationIgnored private var keyObserver: NSObjectProtocol?

    /// Stores of all open windows, so menu commands can find the key window's tabs even
    /// when focus sits in an AppKit view (which SwiftUI focused values don't see).
    @ObservationIgnored private static var all: [WeakStore] = []

    /// The store of the key (or, failing that, main) window.
    static var active: TabStore? {
        all.removeAll { $0.store == nil }
        let stores = all.compactMap(\.store)
        return stores.first { $0.window != nil && $0.window === NSApp.keyWindow }
            ?? stores.first { $0.window != nil && $0.window === NSApp.mainWindow }
    }
    @ObservationIgnored var onLastTabClosed: (() -> Void)?
    @ObservationIgnored private var palette: TerminalPalette = .dark

    func apply(palette: TerminalPalette) {
        self.palette = palette
        for session in sessions.values { session.apply(palette: palette) }
    }

    /// The window is going away (not quitting): it no longer counts for the session.
    @ObservationIgnored var isClosed = false

    init(workspace: Workspace? = nil, restoring window: LastSession.Window? = nil) {
        Self.all.append(WeakStore(store: self))
        Self.lastActive = self
        AppWorkspaces.startAutosave()
        if let workspace {
            load(workspace)
        } else if let window {
            restore(window)
        } else {
            newTab()
        }
    }

    /// Reopens a window of the last session (its tabs and their output).
    private func restore(_ window: LastSession.Window) {
        if let id = window.workspaceID, let ws = AppWorkspaces.store.workspace(id) {
            workspaceID = id
            workspaceName = ws.name
        }
        openTabs(window.tabs, groups: window.groups, selectedIndex: window.selectedIndex)
    }

    // MARK: - Workspaces

    /// One untouched, idle tab and no workspace: safe to replace with a workspace.
    var isPristine: Bool {
        guard let only = sessions.values.first else { return false }
        return WorkspaceOpenPolicy.canReplace(tabCount: sessions.count, hasWorkspace: workspaceID != nil,
                                              didRunCommand: only.hasRunCommands,
                                              hasRunningProcess: only.hasRunningProcess)
    }

    /// The current tabs as savable workspace tabs, plus the selected index.
    func snapshot() -> (tabs: [WorkspaceTab], groups: [TabGroup], selectedIndex: Int?) {
        let saved = grouping.saved(list.ids)
        let tabs = zip(orderedSessions, saved.tabGroups).map { session, group in
            WorkspaceTab(directory: session.currentDirectory ?? NSHomeDirectory(),
                         name: session.hasCustomName ? session.customName : nil,
                         environment: session.environment == TabEnvironment() ? nil : session.environment,
                         aliases: session.aliases == TabEnvironment() ? nil : session.aliases,
                         note: session.note.isEmpty ? nil : session.note,
                         logID: session.logID,
                         group: group)
        }
        let selected = list.selected.flatMap { list.ids.firstIndex(of: $0) }
        return (tabs, saved.groups, selected)
    }

    /// Replaces this window's tabs with the workspace's tabs (old shells are ended).
    func load(_ workspace: Workspace) {
        closeTabsForReplace()
        openTabs(workspace.tabs, groups: workspace.groups, selectedIndex: workspace.selectedIndex)
        workspaceID = workspace.id
        workspaceName = workspace.name
    }

    /// Workspace → New Workspace: one fresh tab in the home folder, not linked to any
    /// workspace (nothing is saved until ⌘S names it).
    func startFresh() {
        closeTabsForReplace()
        openTabs([], groups: nil, selectedIndex: nil)
        detachWorkspace()
    }

    /// Ends the current tabs before they are replaced. A workspace's tabs keep their
    /// output (it comes back when the workspace is opened again); other tabs count as closed.
    private func closeTabsForReplace() {
        if workspaceID != nil {
            if AppWorkspaces.autosaveEnabled { AppWorkspaces.autosave(self) }
            for session in sessions.values { session.flushLog(stopped: .workspaceClosed) }
        } else {
            for session in sessions.values { session.deleteLog() }
        }
        terminateAll()
    }

    /// Replaces the tab list with these saved tabs.
    private func openTabs(_ tabs: [WorkspaceTab], groups: [TabGroup]?, selectedIndex: Int?) {
        list = TabList<UUID>()
        grouping = TabGrouping<UUID>()
        renamingGroup = nil
        let home = NSHomeDirectory()
        for tab in tabs {
            var env = tab.environment ?? TabEnvironment()
            // An inherited environment that was deleted since: treat as None.
            if env.inheritsFrom != nil, AppEnvironments.store.environment(env.inheritsFrom) == nil { env.inheritsFrom = nil }
            var aliases = tab.aliases ?? TabEnvironment()
            if aliases.inheritsFrom != nil, AppAliases.store.environment(aliases.inheritsFrom) == nil { aliases.inheritsFrom = nil }
            newTab(directory: tab.resolvedDirectory(home: home, fileExists: { FileManager.default.fileExists(atPath: $0) }),
                   name: tab.name, environment: env, aliases: aliases, note: tab.note ?? "", logID: tab.logID)
        }
        if list.ids.isEmpty { newTab(directory: home) }
        if let index = selectedIndex { list.select(index: index) }
        // Groups match tabs by position (not when an empty list got a fresh home tab).
        if list.ids.count == tabs.count {
            grouping = TabGrouping.restored(ids: list.ids, tabGroups: tabs.map(\.group), groups: groups)
            list.reorder(grouping.ordered(list.ids))
        }
    }

    /// Marks this window as showing `workspace` (after Save As or a rename).
    func adopt(_ workspace: Workspace) {
        workspaceID = workspace.id
        workspaceName = workspace.name
    }

    /// Forgets the workspace link (e.g. after the workspace was deleted).
    func detachWorkspace() {
        workspaceID = nil
        workspaceName = nil
    }

    static var allStores: [TabStore] {
        all.removeAll { $0.store == nil }
        return all.compactMap(\.store)
    }

    private func observeKeyWindow() {
        if let keyObserver { NotificationCenter.default.removeObserver(keyObserver) }
        guard let window else { return }
        keyObserver = NotificationCenter.default.addObserver(forName: NSWindow.didBecomeKeyNotification, object: window,
                                                             queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { TabStore.lastActive = self }
        }
    }

    var orderedSessions: [TerminalSession] {
        list.ids.compactMap { sessions[$0] }
    }

    var selectedSession: TerminalSession? {
        list.selected.flatMap { sessions[$0] }
    }

    /// Opens a tab; without a directory it starts where the current tab is. With a
    /// `logID`, the tab shows the output saved under it.
    func newTab(directory: String? = nil, name: String? = nil, environment: TabEnvironment = TabEnvironment(),
                aliases: TabEnvironment = TabEnvironment(), note: String = "", logID: UUID? = nil, group: UUID? = nil) {
        let start = directory ?? selectedSession?.currentDirectory ?? NSHomeDirectory()
        // One open tab per log folder: if another tab already shows this log (the same
        // workspace opened twice), this one starts a log of its own.
        let restoreID = logID.flatMap { id in
            (Self.allStores + [self]).contains { $0.sessions.values.contains { $0.logID == id } } ? nil : id
        }
        let session = TerminalSession(startDirectory: start, logID: restoreID ?? UUID())
        if restoreID != nil { session.restoreLog() }
        session.customName = name
        session.note = note
        session.environment = environment
        session.aliases = aliases
        let id = session.id
        session.onExit = { [weak self] in self?.remove(id) }
        session.apply(palette: palette)
        sessions[id] = session
        list.append(id)
        // ⌘T and + open a tab outside any group; "New Tab in Group" passes its group.
        if let group {
            grouping.assign(id, to: group)
            grouping.setCollapsed(group, false)
        }
        applyGroupOrder()
        session.start()
    }

    func select(_ id: UUID) {
        list.select(id)
        revealSelected()
    }
    /// Drag-and-drop in the sidebar (offsets into `grouping.rows(list.ids)`): tabs move
    /// within or between groups, headers move their group.
    func drop(fromOffsets source: IndexSet, toOffset destination: Int) {
        list.reorder(grouping.drop(list.ids, fromOffsets: source, toOffset: destination))
    }
    /// ⌘1–9 counts every tab; picking one inside a collapsed group opens the group.
    func select(index: Int) {
        list.select(index: index)
        revealSelected()
    }
    /// ⌃Tab / ⌃⇧Tab pass over tabs hidden in collapsed groups.
    func selectNext() { list.selectNext(skipping: grouping.isHidden) }
    func selectPrevious() { list.selectPrevious(skipping: grouping.isHidden) }

    // MARK: - Groups

    /// Puts the tab in a new group and starts editing the group's name.
    func moveToNewGroup(_ tab: UUID) {
        let group = grouping.newGroup(with: tab)
        applyGroupOrder()
        renamingGroup = group
    }

    /// Moves the tab into `group`, or out of its group with nil.
    func move(_ tab: UUID, toGroup group: UUID?) {
        grouping.assign(tab, to: group)
        if let group { grouping.setCollapsed(group, false) }
        applyGroupOrder()
    }

    func renameGroup(_ group: UUID, to name: String) -> Bool {
        grouping.rename(group, to: name)
    }

    func toggleGroup(_ group: UUID) {
        guard let current = grouping.group(group) else { return }
        grouping.setCollapsed(group, !current.collapsed)
    }

    func ungroup(_ group: UUID) {
        grouping.ungroup(group)
        if renamingGroup == group { renamingGroup = nil }
        applyGroupOrder()
    }

    func moveGroup(_ group: UUID, by delta: Int) {
        grouping.moveGroup(group, by: delta)
        applyGroupOrder()
    }

    /// Opens a tab in `group`, starting in the folder of the group's last tab.
    func newTab(inGroup group: UUID) {
        guard let last = list.ids.last(where: { grouping.group(of: $0)?.id == group }) else { return }
        newTab(directory: sessions[last]?.currentDirectory, group: group)
    }

    private func applyGroupOrder() {
        list.reorder(grouping.ordered(list.ids))
    }

    private func revealSelected() {
        if let id = list.selected, let group = grouping.group(of: id), group.collapsed {
            grouping.setCollapsed(group.id, false)
        }
    }

    func requestCloseSelected() {
        if let id = list.selected { requestClose(id) }
    }

    /// Closes a tab, asking first if a program is still running in it.
    func requestClose(_ id: UUID) {
        guard let session = sessions[id] else { return }
        guard session.hasRunningProcess, let window else {
            close(id)
            return
        }
        let alert = NSAlert()
        alert.messageText = "A process is still running in this tab."
        alert.informativeText = "Closing the tab will terminate it."
        alert.addButton(withTitle: "Close")
        alert.addButton(withTitle: "Cancel")
        alert.beginSheetModal(for: window) { [weak self] response in
            if response == .alertFirstButtonReturn { self?.close(id) }
        }
    }

    /// The window is closing (not quitting): a workspace keeps its tabs' output; the last
    /// window's tabs are kept for the next launch; other tabs count as closed.
    func closeWindow(isLastWindow: Bool) {
        if workspaceID != nil {
            if AppWorkspaces.autosaveEnabled { AppWorkspaces.autosave(self) }
            for session in sessions.values { session.flushLog(stopped: .workspaceClosed) }
        } else if isLastWindow {
            for session in sessions.values { session.flushLog(stopped: .windowClosed) }
        } else {
            for session in sessions.values { session.deleteLog() }
        }
    }

    /// Saves every tab's output now (quit); running blocks are saved as stopped.
    func flushLogs(stopped: StopReason) {
        for session in sessions.values { session.flushLog(stopped: stopped) }
    }

    /// Ends every shell, e.g. when the window goes away.
    func terminateAll() {
        for session in sessions.values {
            session.onExit = nil
            session.terminate()
        }
        sessions.removeAll()
    }

    private func close(_ id: UUID) {
        guard let session = sessions[id] else { return }
        session.onExit = nil
        session.terminate()
        remove(id)
    }

    private func remove(_ id: UUID) {
        guard let session = sessions.removeValue(forKey: id) else { return }
        // A closed tab's saved output goes with it (not shells ending because AEOT quits).
        if !AppSession.isTerminating { session.deleteLog() }
        list.remove(id)
        grouping.remove(id)
        if list.ids.isEmpty { onLastTabClosed?() }
    }
}

private struct WeakStore {
    weak var store: TabStore?
}

/// What replaces a window's tabs once the user confirms.
enum PendingReplace: Equatable {
    case workspace(Workspace)
    /// Workspace → New Workspace.
    case fresh

    var key: String {
        switch self {
        case .workspace(let ws): ws.id.uuidString
        case .fresh: "fresh"
        }
    }
}
