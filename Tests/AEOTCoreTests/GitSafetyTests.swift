import Foundation
import Testing
@testable import AEOTCore

@Test func filterDriverNamesAreParsedFromNulSeparatedKeys() {
    let out = "filter.lfs.clean\0filter.lfs.smudge\0filter.a=b.clean\0filter.x.y.process\0filter..clean\0other.key\0"
    #expect(GitSafety.filterDrivers(fromConfigNames: out) == ["lfs", "a=b", "x.y"])
}

@Test func readOnlyConfigEmptiesEveryDriverAndSignatures() {
    let pairs = GitSafety.readOnlyConfig(filterDrivers: ["a=b"])
    #expect(pairs.contains { $0.key == "log.showSignature" && $0.value == "false" })
    #expect(pairs.contains { $0.key == "filter.a=b.clean" && $0.value == "" })
    let env = GitSafety.environment(for: pairs)
    #expect(env["GIT_CONFIG_COUNT"] == "\(pairs.count)" && env["GIT_CONFIG_KEY_1"] == "filter.a=b.clean")
}

/// A repo with hostile config: read-only calls made the way AEOT makes them run nothing.
@Test func hostileRepoConfigRunsNothingOnReadOnlyCalls() throws {
    let git = "/usr/bin/git"
    guard FileManager.default.isExecutableFile(atPath: git) else { return }
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("aeot-git-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let marker = dir.appendingPathComponent("RAN").path
    let evil = dir.appendingPathComponent("evil.sh")
    try "#!/bin/sh\ntouch '\(marker)'\ncat\n".write(to: evil, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: evil.path)

    @discardableResult
    func run(_ args: [String], env extra: [String: String] = [:]) throws -> String {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: git)
        p.arguments = ["-C", dir.path, "-c", "core.fsmonitor=false", "-c", "user.email=t@t", "-c", "user.name=t", "-c", "commit.gpgsign=false"] + args
        var env = ProcessInfo.processInfo.environment
        env["GIT_TERMINAL_PROMPT"] = "0"
        // Only the repo's own config: the machine's (e.g. git-lfs's filter.lfs) would change
        // which drivers the test sees.
        env["GIT_CONFIG_GLOBAL"] = "/dev/null"
        env["GIT_CONFIG_NOSYSTEM"] = "1"
        env.merge(extra) { _, new in new }
        p.environment = env
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        p.standardInput = FileHandle.nullDevice
        try p.run()
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return String(decoding: data, as: UTF8.self)
    }

    try run(["init", "-q", "."])
    try "*.txt filter=x\n*.md filter=a=b\n".write(to: dir.appendingPathComponent(".gitattributes"), atomically: true, encoding: .utf8)
    try "hi\n".write(to: dir.appendingPathComponent("f.txt"), atomically: true, encoding: .utf8)
    try "hi\n".write(to: dir.appendingPathComponent("g.md"), atomically: true, encoding: .utf8)
    try run(["add", "-A"])
    try run(["commit", "-qm", "init"])
    try run(["config", "filter.x.clean", evil.path])
    try run(["config", "filter.a=b.clean", evil.path])
    try run(["config", "log.showSignature", "true"])
    try run(["config", "gpg.program", evil.path])
    try "more\n".write(to: dir.appendingPathComponent("f.txt"), atomically: true, encoding: .utf8)
    try "more\n".write(to: dir.appendingPathComponent("g.md"), atomically: true, encoding: .utf8)

    let drivers = GitSafety.filterDrivers(fromConfigNames: try run(["config", "-z", "--name-only", "--get-regexp", "^filter\\."]))
    #expect(Set(drivers) == ["x", "a=b"])
    let safe = GitSafety.environment(for: GitSafety.readOnlyConfig(filterDrivers: drivers))
    try run(["status", "--porcelain=v2", "-z"], env: safe)
    try run(["diff", "--no-ext-diff", "--no-textconv"], env: safe)
    try run(["log", "-1", "--format=%s"], env: safe)
    #expect(!FileManager.default.fileExists(atPath: marker))
    // Without the settings the same repo does run the program (the test catches a real risk).
    try run(["diff", "--no-ext-diff", "--no-textconv"])
    #expect(FileManager.default.fileExists(atPath: marker))
}
