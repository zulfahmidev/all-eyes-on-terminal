import Foundation
import Testing
@testable import AEOTCore

private func runZsh(_ script: String, _ command: String) throws -> String {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("aeot-es-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let file = dir.appendingPathComponent("env.zsh")
    try script.write(to: file, atomically: true, encoding: .utf8)
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/bin/zsh")
    p.arguments = ["-f", "-c", "source \(file.path); \(command)"]
    p.environment = ["PATH": "/usr/bin:/bin", "KEEP": "orig"]
    let pipe = Pipe(); p.standardOutput = pipe
    try p.run(); p.waitUntilExit()
    return String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
}

@Test func quotesValuesSafely() throws {
    let tricky = "a'b $(echo pwned) `id` \"q\" \\ $HOME\nline2"
    let script = EnvScript.script(effective: ["K": tricky], previouslyApplied: [])
    #expect(try runZsh(script, "printf %s \"$K\"") == tricky)
}
@Test func droppedVariablesRestoreOriginalOrUnset() throws {
    let first = EnvScript.script(effective: ["KEEP": "aeot", "NEW": "x"], previouslyApplied: [])
    let second = EnvScript.script(effective: [:], previouslyApplied: ["KEEP", "NEW"])
    let out = try runZsh(first + "\n" + second, "printf '%s|%s' \"$KEEP\" \"${NEW-unset}\"")
    #expect(out == "orig|unset")
}
@Test func scriptIsSortedExports() throws {
    let s = EnvScript.script(effective: ["B": "2", "A": "1"], previouslyApplied: [])
    let a = try #require(s.range(of: "export A='1'")), b = try #require(s.range(of: "export B='2'"))
    #expect(a.lowerBound < b.lowerBound)
}

@Test func droppingANameAEOTNeverAppliedLeavesTheShellValue() throws {
    // KEEP=orig comes from the launch env; AEOT wrote and removed KEEP before any command ran.
    let script = EnvScript.script(effective: [:], previouslyApplied: ["KEEP"])
    #expect(try runZsh(script, "printf %s \"${KEEP-unset}\"") == "orig")
}

@Test func specialShellVariablesDoNotStopTheRest() throws {
    // GID/UID are common in docker-style .env files; zsh refuses to set some of them.
    let script = EnvScript.script(effective: ["API_URL": "a", "GID": "1000", "POSTGRES_URL": "p", "UID": "1000", "ZZZ": "z"], previouslyApplied: [])
    #expect(try runZsh(script, "printf '%s|%s|%s' \"$API_URL\" \"$POSTGRES_URL\" \"$ZZZ\"") == "a|p|z")
}
