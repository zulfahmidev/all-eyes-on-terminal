import AEOTCore
import SwiftUI

struct WorkspaceCommands: Commands {
    @Environment(\.openWindow) private var openWindow
    private let workspaces = AppWorkspaces.store

    var body: some Commands {
        CommandMenu("Workspace") {
            Button("New Workspace") { AppWorkspaces.newWorkspace(openWindow: openWindow) }
                .keyboardShortcut("n", modifiers: [.command, .shift])
            Divider()
            Button("Save Workspace") {
                if let tabs = TabStore.active ?? TabStore.lastActive { AppWorkspaces.save(tabs) }
            }
            .keyboardShortcut("s")
            Button("Save Workspace As…") {
                if let tabs = TabStore.active ?? TabStore.lastActive { tabs.savingWorkspace = true }
            }
            .keyboardShortcut("s", modifiers: [.command, .shift])
            Divider()
            Menu("Open Workspace") {
                if workspaces.workspaces.isEmpty {
                    Text("No Saved Workspaces")
                } else {
                    ForEach(workspaces.workspaces) { ws in
                        Button(ws.name) { AppWorkspaces.open(ws, openWindow: openWindow) }
                    }
                }
            }
            Divider()
            Button("Manage Workspaces…") {
                AppPanel.openSettings(.workspaces, openWindow: openWindow)
            }
        }
    }
}
