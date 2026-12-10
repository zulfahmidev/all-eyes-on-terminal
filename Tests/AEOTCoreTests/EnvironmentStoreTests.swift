import Foundation
import Testing
@testable import AEOTCore

private func tempFile() -> URL {
    FileManager.default.temporaryDirectory.appendingPathComponent("aeot-env-\(UUID().uuidString)/environments.json")
}

@Test func environmentStoreCrudAndPersistence() throws {
    let url = tempFile()
    let s = EnvironmentStore(fileURL: url)
    let a = try s.create(name: "Staging", variables: [EnvVariable(name: "A", values: ["1"])])
    var edited = a
    edited.variables.append(EnvVariable(name: "B", values: ["2", "3"], selectedIndex: 1))
    s.update(edited)
    try s.rename(a.id, to: "Stage")
    let copy = try #require(s.duplicate(a.id))
    #expect(copy.name == "Stage copy" && copy.variables.count == 2)
    let reloaded = EnvironmentStore(fileURL: url)
    #expect(reloaded.environments.map(\.name) == ["Stage", "Stage copy"])
    #expect(reloaded.environment(a.id)?.variables[1].value == "3")
    s.delete(copy.id)
    #expect(EnvironmentStore(fileURL: url).environments.count == 1)
    #expect(throws: WorkspaceError.nameTaken) { try s.create(name: "stage", variables: []) }
}
@Test func environmentFileIsPrivate() throws {
    let url = tempFile()
    _ = try EnvironmentStore(fileURL: url).create(name: "X", variables: [])
    let perms = try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? NSNumber
    #expect(perms?.intValue == 0o600)
}
@Test func uniqueNameForImports() throws {
    let s = EnvironmentStore(fileURL: tempFile())
    _ = try s.create(name: ".env.local", variables: [])
    #expect(s.uniqueName(".env.local") == ".env.local 2")
    #expect(s.uniqueName("fresh") == "fresh")
}
