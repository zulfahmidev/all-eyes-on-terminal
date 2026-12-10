import Foundation
import Testing
@testable import AEOTCore

@Test func quotesForShell() {
    #expect(ShellQuote.quote("/Users/z/My Docs") == "'/Users/z/My Docs'")
    #expect(ShellQuote.quote("it's") == "'it'\\''s'")
}
@Test func ancestorsOfPath() {
    #expect(PathAncestors.list("/Users/z/DEV/api") == ["/Users/z/DEV", "/Users/z", "/Users", "/"])
    #expect(PathAncestors.list("/") == [])
    #expect(PathAncestors.list("/tmp/") == ["/"])
}
@Test func nodeVersionFromPath() {
    #expect(NodeVersions.version(fromNodePath: "/Users/z/.nvm/versions/node/v22.20.0/bin/node") == "v22.20.0")
    #expect(NodeVersions.version(fromNodePath: "/opt/homebrew/bin/node") == "system")
    #expect(NodeVersions.version(fromNodePath: nil) == nil)
    #expect(NodeVersions.version(fromNodePath: "") == nil)
}
@Test func sortsVersionsNewestFirst() {
    #expect(NodeVersions.sort(["v9.11.2", "v22.20.0", "v10.0.0", "v18.19.1", "junk"]) == ["v22.20.0", "v18.19.1", "v10.0.0", "v9.11.2"])
}
@Test func installedVersionsFromNvmDir() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("aeot-nvm-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: dir) }
    for v in ["v18.19.1", "v22.20.0", ".hidden"] {
        try FileManager.default.createDirectory(at: dir.appendingPathComponent("versions/node/\(v)"), withIntermediateDirectories: true)
    }
    #expect(NodeVersions.installed(in: dir) == ["v22.20.0", "v18.19.1"])
    #expect(NodeVersions.installed(in: dir.appendingPathComponent("missing")) == [])
}
@Test func parsesBranchList() {
    #expect(GitBranches.parse("main\nfeature/x\n\nstaging-hub\n") == ["main", "feature/x", "staging-hub"])
    #expect(GitBranches.parse("") == [])
}

@Test func controlCharactersAreNeverSentRaw() throws {
    // ^U in a folder name would otherwise erase the line in zsh's editor and run the rest.
    let name = "x\u{15}touch PWNED;: '"
    let quoted = ShellQuote.quote(name)
    #expect(!quoted.unicodeScalars.contains { $0.value < 0x20 || $0.value == 0x7f })
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/bin/zsh")
    p.arguments = ["-f", "-c", "printf %s \(quoted)"]
    let pipe = Pipe(); p.standardOutput = pipe
    try p.run(); p.waitUntilExit()
    #expect(String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self) == name)
}
@Test func nvmRootFromNodePath() {
    #expect(NodeVersions.nvmRoot(fromNodePath: "/Users/z/.nvm/versions/node/v22.20.0/bin/node") == "/Users/z/.nvm")
    #expect(NodeVersions.nvmRoot(fromNodePath: "/opt/homebrew/bin/node") == nil)
}
@Test func localBranchesFromFilesWithoutGit() throws {
    let repo = FileManager.default.temporaryDirectory.appendingPathComponent("aeot-br-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: repo) }
    let heads = repo.appendingPathComponent(".git/refs/heads/feature")
    try FileManager.default.createDirectory(at: heads, withIntermediateDirectories: true)
    try "ref: refs/heads/main\n".write(to: repo.appendingPathComponent(".git/HEAD"), atomically: true, encoding: .utf8)
    try "abc\n".write(to: repo.appendingPathComponent(".git/refs/heads/main"), atomically: true, encoding: .utf8)
    try "abc\n".write(to: heads.appendingPathComponent("x"), atomically: true, encoding: .utf8)
    try "# pack-refs\nabc refs/heads/release\nabc refs/tags/v1\ndef refs/heads/main\n^abc\n".write(to: repo.appendingPathComponent(".git/packed-refs"), atomically: true, encoding: .utf8)
    #expect(Set(GitBranch.localBranches(at: repo.appendingPathComponent("sub").path)) == ["main", "feature/x", "release"])
    #expect(GitBranch.localBranches(at: FileManager.default.temporaryDirectory.path).isEmpty)
}

@Test func pickerFilterIsCaseInsensitiveAndKeepsOrder() {
    let items = ["api-core", "services-channel_service", "web-catalog", "API-gateway"]
    #expect(ChipFilter.filter(items, query: "") == items)
    #expect(ChipFilter.filter(items, query: " api ") == ["api-core", "API-gateway"])
    #expect(ChipFilter.filter(items, query: "zzz").isEmpty)
}
@Test func folderChipShowsOnlyTheFolderName() {
    #expect(ChipFilter.folderName("/Users/z/code/acme/services-channel_service", home: "/Users/z") == "services-channel_service")
    #expect(ChipFilter.folderName("/Users/z", home: "/Users/z") == "~")
    #expect(ChipFilter.folderName("/", home: "/Users/z") == "/")
}

@Test func nodeProjectDetection() {
    let files: Set<String> = ["/w/api/package.json", "/w/legacy/.nvmrc", "/w/api/.git"]
    let exists: (String) -> Bool = { files.contains($0) }
    #expect(NodeProject.isNodeProject("/w/api", home: "/Users/z", fileExists: exists))
    #expect(NodeProject.isNodeProject("/w/api/src/routes", home: "/Users/z", fileExists: exists))   // inside the project
    #expect(NodeProject.isNodeProject("/w/legacy", home: "/Users/z", fileExists: exists))
    #expect(!NodeProject.isNodeProject("/w/go-service", home: "/Users/z", fileExists: exists))
    #expect(!NodeProject.isNodeProject("/Users/z", home: "/Users/z", fileExists: { $0 == "/Users/z/package.json" }) == false)
}
