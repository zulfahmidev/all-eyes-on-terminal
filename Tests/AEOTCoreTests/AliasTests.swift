import Foundation
import Testing
@testable import AEOTCore

private func zsh(_ script: String, _ command: String) throws -> String {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("aeot-al-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let file = dir.appendingPathComponent("a.zsh")
    try script.write(to: file, atomically: true, encoding: .utf8)
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/bin/zsh")
    // Aliases are expanded when a line is parsed, so define them before `eval`.
    p.arguments = ["-f", "-c", "alias keep='echo from-rc'; source \(file.path); eval \(ShellQuote.quote(command))"]
    let pipe = Pipe(); p.standardOutput = pipe
    try p.run(); p.waitUntilExit()
    return String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
}

@Test func aliasNames() {
    for ok in ["gs", "k8s-ctx", "ll", "dc.up", "a:b", "_x"] { #expect(AliasName.isValid(ok), "\(ok)") }
    for bad in ["", "-x", "a b", "a=b", "a'b", "a$b", "ü"] { #expect(!AliasName.isValid(bad), "\(bad)") }
}
@Test func aliasScriptDefinesQuotedAliases() throws {
    let script = AliasScript.script(aliases: ["hi": "echo 'it''s' \"$HOME\"x", "keep": "echo from-aeot"], previouslyApplied: [])
    // zsh expands $HOME from the environment, which can differ from the account's home folder.
    let home = ProcessInfo.processInfo.environment["HOME"] ?? NSHomeDirectory()
    #expect(try zsh(script, "hi") == "its \(home)x\n")
    #expect(try zsh(script, "keep") == "from-aeot\n")
}
@Test func removedAliasRestoresTheOriginalOrIsRemoved() throws {
    let first = AliasScript.script(aliases: ["keep": "echo from-aeot", "tmp": "echo t"], previouslyApplied: [])
    let second = AliasScript.script(aliases: [:], previouslyApplied: ["keep", "tmp"])
    #expect(try zsh(first + second, "keep; whence -w tmp || echo none") == "from-rc\ntmp: none\nnone\n")
}
@Test func invalidAliasNamesAreSkipped() {
    #expect(!AliasScript.script(aliases: ["bad name": "x"], previouslyApplied: []).contains("bad name"))
}

@Test func tabAliasesUseAliasNameRules() throws {
    var t = TabEnvironment()
    t.override(EnvVariable(name: "k8s-ctx", values: ["kubectl config current-context"]), isValid: AliasName.isValid)
    #expect(t.effective(global: nil) == ["k8s-ctx": "kubectl config current-context"])
    var set = EnvironmentSet(id: UUID(), name: "Git", variables: [], createdAt: Date(), updatedAt: Date())
    try set.upsert(EnvVariable(name: "g.s", values: ["git status"]), isValid: AliasName.isValid)
    try set.renameVariable(from: "g.s", to: "gs-x", isValid: AliasName.isValid)
    #expect(set.variables.map(\.name) == ["gs-x"])
}
@Test func workspaceTabsCarryAliases() throws {
    let tab = WorkspaceTab(directory: "/a", aliases: TabEnvironment(variables: [EnvVariable(name: "gs", values: ["git status"])]))
    let back = try JSONDecoder().decode(WorkspaceTab.self, from: JSONEncoder().encode(tab))
    #expect(back == tab)
}

@Test func aliasArgumentPlaceholdersAreDetectedOutsideSingleQuotes() {
    for yes in ["npx gulp test --file $1 --watch", "echo \"$@\" done", "cp ${1} ${2}", "echo $*", "echo \"$1\""] {
        #expect(AliasArgs.usesArguments(yes), "\(yes)")
    }
    for no in ["npx gulp test --file", "awk '{print $1}'", "echo \\$1", "echo $HOME", "echo $", "echo '$@'"] {
        #expect(!AliasArgs.usesArguments(no), "\(no)")
    }
}
@Test func trailingArgumentsAndPlaceholdersBothWork() throws {
    let script = AliasScript.script(aliases: ["start-test": "echo npx gulp test --file", "mid": "echo a $1 b \"$2\" c", "all": "echo \"<$@>\""],
                                    previouslyApplied: [])
    #expect(try zsh(script, "start-test blablabla") == "npx gulp test --file blablabla\n")
    #expect(try zsh(script, "mid x 'y z'") == "a x b y z c\n")
    #expect(try zsh(script, "all 1 2 3") == "<1 2 3>\n")
}
@Test func switchingAndRemovingArgumentAliasesCleansUpTheFunction() throws {
    let first = AliasScript.script(aliases: ["t": "echo got $1"], previouslyApplied: [])
    let plain = AliasScript.script(aliases: ["t": "echo plain"], previouslyApplied: ["t"])
    #expect(try zsh(first + plain, "t x; whence -w _aeot_a_t || echo gone") == "plain x\n_aeot_a_t: none\ngone\n")
    let removed = AliasScript.script(aliases: [:], previouslyApplied: ["t"])
    #expect(try zsh(first + removed, "whence -w t _aeot_a_t || echo gone") == "t: none\n_aeot_a_t: none\ngone\n")
}
@Test func hostileArgumentAliasRunsNothingWhenDefined() throws {
    let marker = FileManager.default.temporaryDirectory.appendingPathComponent("aeot-pwn-\(UUID().uuidString)").path
    let hostile = "echo $1'; touch \(marker); '} ; touch \(marker); { $(touch \(marker))"
    let script = AliasScript.script(aliases: ["h": hostile], previouslyApplied: [])
    _ = try zsh(script, "true")
    #expect(!FileManager.default.fileExists(atPath: marker))
}
