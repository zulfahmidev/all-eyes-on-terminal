import Testing
@testable import AEOTCore

@Test func pressingTheActiveIconClosesThePanel() {
    #expect(RightPanelMode.tab.pressing(.tab) == .closed)
    #expect(RightPanelMode.settings.pressing(.settings) == .closed)
}
@Test func pressingTheOtherIconSwitchesMode() {
    #expect(RightPanelMode.tab.pressing(.settings) == .settings)
    #expect(RightPanelMode.settings.pressing(.tab) == .tab)
    #expect(RightPanelMode.closed.pressing(.tab) == .tab)
    #expect(RightPanelMode.closed.pressing(.settings) == .settings)
    #expect(RightPanelMode.tab.pressing(.closed) == .closed)
}
@Test func storedModeWinsOverLegacyFlag() {
    #expect(RightPanelMode.resolve(stored: "settings", legacyVisible: false) == .settings)
    #expect(RightPanelMode.resolve(stored: "closed", legacyVisible: true) == .closed)
}
@Test func legacyFlagIsMigrated() {
    #expect(RightPanelMode.resolve(stored: nil, legacyVisible: true) == .tab)
    #expect(RightPanelMode.resolve(stored: nil, legacyVisible: false) == .closed)
    #expect(RightPanelMode.resolve(stored: nil, legacyVisible: nil) == .tab)
}
@Test func unknownStoredValueFallsBackToLegacy() {
    #expect(RightPanelMode.resolve(stored: "bogus", legacyVisible: false) == .closed)
    #expect(RightPanelMode.resolve(stored: "", legacyVisible: nil) == .tab)
}

@Test func settingsCommandTogglesOnlyWhileAWindowIsShown() {
    #expect(RightPanelMode.settings.settingsCommand(windowShown: true) == .closed)
    #expect(RightPanelMode.tab.settingsCommand(windowShown: true) == .settings)
    // No window on screen: ⌘, brings one up with Settings, never closes it.
    #expect(RightPanelMode.settings.settingsCommand(windowShown: false) == .settings)
    #expect(RightPanelMode.closed.settingsCommand(windowShown: false) == .settings)
}
