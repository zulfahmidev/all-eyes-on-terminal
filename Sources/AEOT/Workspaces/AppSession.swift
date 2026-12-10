import AppKit
import AEOTCore

/// The windows and tabs open when AEOT last closed (`lastsession.json`), reopened for the
/// first window when "Reopen last tabs at launch" is on.
@MainActor
enum AppSession {
    /// Preferences → Session → "Reopen last tabs at launch" (on by default).
    static let reopenKey = "reopenLastTabs"
    static var reopenEnabled: Bool { UserDefaults.standard.object(forKey: reopenKey) as? Bool ?? true }

    static let store = LastSessionStore(fileURL: AppEnvironments.supportDirectory.appendingPathComponent("lastsession.json"))
    /// Set once quitting starts: windows going away then are not "closed" by the user.
    private(set) static var isTerminating = false
    private static var queued: [LastSession.Window] = []
    private static var lastSaved: LastSession?

    /// Windows still open (not being closed).
    static var openStores: [TabStore] { TabStore.allStores.filter { !$0.isClosed } }

    /// At launch: forget the session if the option is off, and remove saved output that no
    /// workspace and no session tab refers to.
    static func prepareAtLaunch() {
        let session = reopenEnabled ? store.load() : nil
        if !reopenEnabled { store.clear() }
        lastSaved = session
        let keep = TabLogReferences.ids(workspaces: AppWorkspaces.store.workspaces, session: session)
        let logs = AppTabLogs.store
        AppTabLogs.queue.async { logs.removeOrphans(keeping: keep) }
    }

    /// The next window to reopen, for a window that is opening. Only when no other window
    /// is open (at launch, or after the last window was closed) or while reopening several.
    static func takeRestoreWindow() -> LastSession.Window? {
        guard reopenEnabled else { return nil }
        if queued.isEmpty, openStores.isEmpty {
            queued = (store.load()?.windows ?? []).filter { !$0.tabs.isEmpty }
        }
        return queued.isEmpty ? nil : queued.removeFirst()
    }

    static var hasQueuedWindows: Bool { !queued.isEmpty }

    /// Writes the open windows' tabs when they changed (2 s timer, window close).
    static func save(_ stores: [TabStore]? = nil) {
        guard reopenEnabled else { return }
        let list = stores ?? openStores
        guard !list.isEmpty else { return }
        let session = LastSession(windows: list.map { tabs in
            let snap = tabs.snapshot()
            return LastSession.Window(workspaceID: tabs.workspaceID, tabs: snap.tabs, groups: snap.groups, selectedIndex: snap.selectedIndex)
        })
        guard session != lastSaved else { return }
        if (try? store.save(session)) != nil { lastSaved = session }
    }

    /// A window is closing (not because AEOT quits).
    static func windowClosing(_ tabs: TabStore) {
        guard !isTerminating else { return }
        tabs.isClosed = true
        let isLast = openStores.isEmpty
        tabs.closeWindow(isLastWindow: isLast)
        // The last window stays the session; otherwise the session is the windows left.
        save(isLast ? [tabs] : nil)
    }

    /// Quitting: save every tab's output (running commands as stopped) and the session,
    /// before any window goes away.
    static func prepareToQuit() {
        guard !isTerminating else { return }
        isTerminating = true
        let stores = openStores
        for tabs in stores { tabs.flushLogs(stopped: .quit) }
        save(stores)
    }
}

/// Lets AEOT save before macOS closes the windows on quit.
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        MainActor.assumeIsolated { AppSession.prepareToQuit() }
        return .terminateNow
    }
}
