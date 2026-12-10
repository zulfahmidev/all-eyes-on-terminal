import AppKit
import AEOTCore
import SwiftUI

/// App-wide saved workspaces and the actions on them shared by menus and Settings.
@MainActor
enum AppWorkspaces {
    static let store = WorkspaceStore(fileURL: fileURL)

    static var fileURL: URL {
        #if DEBUG
        if let override = ProcessInfo.processInfo.environment["AEOT_WORKSPACES_FILE"] {
            return URL(fileURLWithPath: override)
        }
        #endif
        return AppEnvironments.standardSupportDirectory.appendingPathComponent("workspaces.json")
    }

    /// A workspace waiting to be loaded by the next window that opens.
    private static var pendingOpen: Workspace?

    static func takePendingOpen() -> Workspace? {
        defer { pendingOpen = nil }
        return pendingOpen
    }

    /// Opens a workspace: focuses a window already showing it; otherwise loads it into the
    /// current window — right away if that window is untouched, else after an inline
    /// warning in it (which also offers a new window). Without a window, opens one.
    static func open(_ workspace: Workspace, openWindow: OpenWindowAction) {
        // Already open in a window: bring that window forward instead of a second copy.
        if let existing = TabStore.allStores.first(where: { store in
            guard store.workspaceID == workspace.id, let w = store.window else { return false }
            return w.isVisible || w.isMiniaturized
        }) {
            if existing.window?.isMiniaturized == true { existing.window?.deminiaturize(nil) }
            existing.window?.makeKeyAndOrderFront(nil)
            return
        }
        guard let target = TabStore.active ?? TabStore.lastActive, let window = target.window,
              window.isVisible || window.isMiniaturized else {
            openInNewWindow(workspace, openWindow: openWindow)
            return
        }
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.makeKeyAndOrderFront(nil)
        if target.isPristine {
            target.load(workspace)
        } else {
            target.pendingReplace = .workspace(workspace)
        }
    }

    /// Workspace → New Workspace: the current window starts over with one unnamed tab —
    /// right away if it is untouched (nothing to do), else after the inline warning.
    /// Without a window, opens one (which starts unnamed anyway).
    static func newWorkspace(openWindow: OpenWindowAction) {
        guard let target = TabStore.active ?? TabStore.lastActive, let window = target.window,
              window.isVisible || window.isMiniaturized else {
            openWindow(id: AEOTApp.mainWindowID)
            return
        }
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.makeKeyAndOrderFront(nil)
        if !target.isPristine { target.pendingReplace = .fresh }
    }

    static func openInNewWindow(_ workspace: Workspace, openWindow: OpenWindowAction) {
        pendingOpen = workspace
        openWindow(id: AEOTApp.mainWindowID)
    }

    // MARK: Autosave

    /// Preferences → Session → "Autosave the open workspace" (on by default).
    static let autosaveKey = "autosaveWorkspace"
    static var autosaveEnabled: Bool { UserDefaults.standard.object(forKey: autosaveKey) as? Bool ?? true }
    private static var autosaveTimer: Timer?

    /// Every 2 s, windows showing a workspace save their tabs if anything changed (folders,
    /// names, env, aliases, notes, order, selection). One timer for all windows.
    static func startAutosave() {
        guard autosaveTimer == nil else { return }
        let timer = Timer(timeInterval: 2, repeats: true) { _ in
            MainActor.assumeIsolated {
                guard !AppSession.isTerminating else { return }
                AppSession.save()
                guard autosaveEnabled else { return }
                for tabs in AppSession.openStores { autosave(tabs) }
            }
        }
        timer.tolerance = 0.5
        RunLoop.main.add(timer, forMode: .common)
        autosaveTimer = timer
    }

    /// Saves the window's workspace if its tabs differ from what is stored.
    static func autosave(_ tabs: TabStore) {
        guard let id = tabs.workspaceID, let saved = store.workspace(id) else { return }
        let snap = tabs.snapshot()
        guard snap.tabs != saved.tabs || snap.selectedIndex != saved.selectedIndex || (snap.groups.isEmpty ? nil : snap.groups) != saved.groups else { return }
        store.update(id, tabs: snap.tabs, groups: snap.groups, selectedIndex: snap.selectedIndex)
    }

    /// ⌘S: updates the window's workspace, or asks for a name (inline, in the sidebar).
    static func save(_ tabs: TabStore) {
        guard let id = tabs.workspaceID, store.workspace(id) != nil else {
            tabs.savingWorkspace = true
            return
        }
        let snap = tabs.snapshot()
        store.update(id, tabs: snap.tabs, groups: snap.groups, selectedIndex: snap.selectedIndex)
    }

    /// Saves the window's tabs as a new workspace; returns an error message or nil.
    @discardableResult
    static func saveAs(_ tabs: TabStore, name: String) -> String? {
        let oldID = tabs.workspaceID.flatMap { store.workspace($0)?.id }
        if oldID != nil, autosaveEnabled { autosave(tabs) }
        let snap = tabs.snapshot()
        let ws: Workspace
        do {
            // Created first: a refused name must leave the old workspace's output untouched.
            ws = try store.create(name: name, tabs: snap.tabs, groups: snap.groups, selectedIndex: snap.selectedIndex)
        } catch {
            return errorText(error, name: name)
        }
        // Already another workspace's tabs: that workspace keeps its output as it is now
        // (as if it closed), and the new one saves only what runs from here on. The
        // blocks stay on screen until the tab closes.
        if oldID != nil {
            for session in tabs.orderedSessions {
                session.flushLog(stopped: .workspaceClosed)
                session.startNewLog()
            }
            let moved = tabs.snapshot()
            store.update(ws.id, tabs: moved.tabs, groups: moved.groups, selectedIndex: moved.selectedIndex)
        }
        tabs.adopt(store.workspace(ws.id) ?? ws)
        return nil
    }

    /// Renames a workspace; returns an error message or nil.
    static func rename(_ workspace: Workspace, to name: String) -> String? {
        do {
            try store.rename(workspace.id, to: name)
            if let renamed = store.workspace(workspace.id) {
                for tabs in TabStore.allStores where tabs.workspaceID == workspace.id { tabs.adopt(renamed) }
            }
            return nil
        } catch {
            return errorText(error, name: name)
        }
    }

    /// Copies a workspace (its current tabs, if it is open); the copy starts without output.
    @discardableResult
    static func duplicate(_ workspace: Workspace) -> Workspace? {
        if autosaveEnabled {
            for tabs in TabStore.allStores where tabs.workspaceID == workspace.id { autosave(tabs) }
        }
        return store.duplicate(workspace.id)
    }

    static func delete(_ workspace: Workspace) {
        // Its tabs' output goes too, unless a tab showing it is still open.
        let open = Set(TabStore.allStores.flatMap(\.orderedSessions).map(\.logID))
        let ids = (store.workspace(workspace.id)?.tabs ?? workspace.tabs).compactMap(\.logID).filter { !open.contains($0) }
        let logs = AppTabLogs.store
        AppTabLogs.queue.async { for id in ids { logs.delete(logID: id) } }
        store.delete(workspace.id)
        for tabs in TabStore.allStores where tabs.workspaceID == workspace.id { tabs.detachWorkspace() }
    }

    private static func errorText(_ error: Error, name: String) -> String {
        switch error as? WorkspaceError {
        case .blankName: "Please enter a name."
        case .nameTaken: "A workspace named \u{201C}\(name.trimmingCharacters(in: .whitespaces))\u{201D} already exists."
        case nil: error.localizedDescription
        }
    }
}
