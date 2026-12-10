import Testing
@testable import AEOTCore

@Test func untouchedSingleTabCanBeReplaced() {
    #expect(WorkspaceOpenPolicy.canReplace(tabCount: 1, hasWorkspace: false, didRunCommand: false, hasRunningProcess: false))
}
@Test func usedOrBusyWindowsAreNeverReplaced() {
    #expect(!WorkspaceOpenPolicy.canReplace(tabCount: 1, hasWorkspace: false, didRunCommand: true, hasRunningProcess: false))
    #expect(!WorkspaceOpenPolicy.canReplace(tabCount: 1, hasWorkspace: false, didRunCommand: false, hasRunningProcess: true))
    #expect(!WorkspaceOpenPolicy.canReplace(tabCount: 2, hasWorkspace: false, didRunCommand: false, hasRunningProcess: false))
    #expect(!WorkspaceOpenPolicy.canReplace(tabCount: 1, hasWorkspace: true, didRunCommand: false, hasRunningProcess: false))
}

@Test func replaceWarningSaysWhatCloses() {
    #expect(WorkspaceOpenPolicy.replaceDetail(tabCount: 1, runningCount: 0) == "The tab in this window will be closed.")
    #expect(WorkspaceOpenPolicy.replaceDetail(tabCount: 1, runningCount: 1) == "The tab in this window will be closed. Its running command will be stopped.")
    #expect(WorkspaceOpenPolicy.replaceDetail(tabCount: 3, runningCount: 1) == "The 3 tabs in this window will be closed. 1 is running a command, which will be stopped.")
    #expect(WorkspaceOpenPolicy.replaceDetail(tabCount: 3, runningCount: 2) == "The 3 tabs in this window will be closed. 2 are running commands, which will be stopped.")
}
@Test func replaceSaveNoteMatchesAutosave() {
    #expect(WorkspaceOpenPolicy.saveNote(workspaceName: "Acme", autosave: true)
            == "\u{201C}Acme\u{201D} is saved automatically, output included.")
    #expect(WorkspaceOpenPolicy.saveNote(workspaceName: "Acme", autosave: false)
            == "Changes to \u{201C}Acme\u{201D} since its last save are lost (\u{2318}S saves).")
    #expect(WorkspaceOpenPolicy.saveNote(workspaceName: nil, autosave: true)
            == "To keep them, save them as a workspace first (\u{21E7}\u{2318}S).")
}
