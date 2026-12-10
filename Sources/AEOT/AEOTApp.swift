import SwiftUI

@main
struct AEOTApp: App {
    static let mainWindowID = "main"
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    init() {
        AppMigration.run()  // first: everything below reads the data folder or preferences
        AppPanel.migrate()
        AppEnvironments.removeStaleSessionFiles()
        AppSession.prepareAtLaunch()
        AppAI.detectClaudeCode()
        CommandNotifier.shared.install()
        // Tab env files can hold secrets: don't leave them on disk after quitting.
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                AppSession.prepareToQuit()
                AppEnvironments.removeStaleSessionFiles()
                AppHistory.saveNow()
            }
        }
    }

    var body: some Scene {
        WindowGroup(id: Self.mainWindowID) {
            MainWindowView()
        }
        // No system title or toolbar: AEOT draws a thin top bar of its own (like Warp).
        .windowStyle(.hiddenTitleBar)
        .commands {
            TabCommands()
            WorkspaceCommands()
        }
    }
}
