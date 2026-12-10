import Foundation
import Testing
@testable import AEOTCore

private func freshDefaults() -> UserDefaults { UserDefaults(suiteName: "aeot-test-\(UUID().uuidString)")! }
@Test func defaults() { let s = SettingsStore(defaults: freshDefaults()); #expect(s.theme == .system && s.transparency == 0 && s.blurEnabled) }
@Test func transparencyIsClamped() {
    let s = SettingsStore(defaults: freshDefaults())
    s.transparency = 0.9; #expect(s.transparency == 0.7)
    s.transparency = -0.1; #expect(s.transparency == 0)
}
@Test func persistsAcrossInstances() {
    let d = freshDefaults()
    let a = SettingsStore(defaults: d); a.theme = .dark; a.transparency = 0.4; a.blurEnabled = false
    let b = SettingsStore(defaults: d); #expect(b.theme == .dark && b.transparency == 0.4 && !b.blurEnabled)
}
@Test func themeTitlesAreEnglish() { #expect(ThemeChoice.allCases.map(\.title) == ["System", "Light", "Dark"]) }

@Test func backgroundAndBlurStyleDefaultsAndPersist() {
    let suite = "aeot-bg-\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    let s = SettingsStore(defaults: defaults)
    #expect(s.background == .gray && s.blurStyle == .light)
    #expect(s.backgroundHex(isDark: true) == 0x1C1C1E && s.backgroundHex(isDark: false) == 0xFFFFFF)
    s.background = .black
    s.blurStyle = .dark
    #expect(s.backgroundHex(isDark: true) == 0x0B0B0C)
    // Light theme keeps white so text stays readable.
    #expect(s.backgroundHex(isDark: false) == 0xFFFFFF)
    s.background = .custom
    s.customBackgroundHex = 0x102030
    let r = SettingsStore(defaults: defaults)
    #expect(r.background == .custom && r.blurStyle == .dark && r.customBackgroundHex == 0x102030)
    #expect(r.backgroundHex(isDark: true) == 0x102030)
}
