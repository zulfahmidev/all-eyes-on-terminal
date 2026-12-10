import Foundation
import Testing
@testable import AEOTCore

private func scratch() -> URL {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("aeot-mig-\(UUID().uuidString)", isDirectory: true)
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir
}

private func permissions(_ url: URL) -> Int? {
    (try? FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions]) as? Int
}

@Test func oldDataFolderMovesToTheNewOneWhenOnlyTheOldExists() throws {
    let root = scratch()
    let old = root.appendingPathComponent("jterm"), new = root.appendingPathComponent("AEOT")
    try FileManager.default.createDirectory(at: old, withIntermediateDirectories: true)
    try Data("{}".utf8).write(to: old.appendingPathComponent("environments.json"))
    try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: old.appendingPathComponent("environments.json").path)

    #expect(LegacyMigration.moveSupportFolder(from: old, to: new) == .moved)
    #expect(!FileManager.default.fileExists(atPath: old.path))
    #expect(FileManager.default.fileExists(atPath: new.appendingPathComponent("environments.json").path))
    #expect(permissions(new) == 0o700)
    #expect(permissions(new.appendingPathComponent("environments.json")) == 0o600)
}

@Test func existingNewFolderIsNeverReplaced() throws {
    let root = scratch()
    let old = root.appendingPathComponent("jterm"), new = root.appendingPathComponent("AEOT")
    try FileManager.default.createDirectory(at: old, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: new, withIntermediateDirectories: true)
    try Data("new".utf8).write(to: new.appendingPathComponent("history.json"))

    #expect(LegacyMigration.moveSupportFolder(from: old, to: new) == .keptExisting)
    #expect(FileManager.default.fileExists(atPath: old.path))
    #expect(try String(contentsOf: new.appendingPathComponent("history.json"), encoding: .utf8) == "new")
}

@Test func noOldFolderMeansNothingToMove() {
    let root = scratch()
    #expect(LegacyMigration.moveSupportFolder(from: root.appendingPathComponent("jterm"),
                                              to: root.appendingPathComponent("AEOT")) == .nothingToMove)
    #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("AEOT").path))
}

@Test func symlinkedOldFolderIsNotFollowed() throws {
    // A link at the old path could point anywhere: AEOT would then keep its data there.
    let root = scratch()
    let elsewhere = root.appendingPathComponent("elsewhere")
    try FileManager.default.createDirectory(at: elsewhere, withIntermediateDirectories: true)
    let old = root.appendingPathComponent("jterm"), new = root.appendingPathComponent("AEOT")
    try FileManager.default.createSymbolicLink(at: old, withDestinationURL: elsewhere)

    #expect(LegacyMigration.moveSupportFolder(from: old, to: new) == .skippedUnsafe)
    #expect(!FileManager.default.fileExists(atPath: new.path))
    #expect(FileManager.default.fileExists(atPath: elsewhere.path))
}

@Test func fileAtTheOldPathIsNotMoved() throws {
    let root = scratch()
    let old = root.appendingPathComponent("jterm"), new = root.appendingPathComponent("AEOT")
    try Data("x".utf8).write(to: old)

    #expect(LegacyMigration.moveSupportFolder(from: old, to: new) == .skippedUnsafe)
    #expect(!FileManager.default.fileExists(atPath: new.path))
}

@Test func oldPreferencesAreCopiedOnceWithoutOverwriting() {
    let defaults = UserDefaults(suiteName: "aeot-mig-\(UUID().uuidString)")!
    defaults.set("dark", forKey: "theme")
    let legacy: [String: Any] = ["theme": "light", "inspectorVisible": false, "sidebarWidth": 240.0]

    #expect(LegacyMigration.copyPreferences(legacy, into: defaults) == 2)
    #expect(defaults.string(forKey: "theme") == "dark")  // the new value wins
    #expect(defaults.object(forKey: "inspectorVisible") as? Bool == false)
    #expect(defaults.double(forKey: "sidebarWidth") == 240)

    // Second launch: nothing is copied again, even if the old domain changed.
    #expect(LegacyMigration.copyPreferences(["sidebarVisible": false], into: defaults) == 0)
    #expect(defaults.object(forKey: "sidebarVisible") == nil)
}

@Test func freshInstallMarksPreferencesAsMigrated() {
    let defaults = UserDefaults(suiteName: "aeot-mig-\(UUID().uuidString)")!
    #expect(LegacyMigration.copyPreferences(nil, into: defaults) == 0)
    #expect(LegacyMigration.copyPreferences(["theme": "light"], into: defaults) == 0)
    #expect(defaults.object(forKey: "theme") == nil)
}
