import Foundation
import Testing
@testable import AEOTCore

private func tempDir() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("aeot-git-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

@Test func branchFromNestedSubdirectory() throws {
    let repo = try tempDir(); defer { try? FileManager.default.removeItem(at: repo) }
    try FileManager.default.createDirectory(at: repo.appendingPathComponent(".git"), withIntermediateDirectories: true)
    try "ref: refs/heads/feature/x\n".write(to: repo.appendingPathComponent(".git/HEAD"), atomically: true, encoding: .utf8)
    let nested = repo.appendingPathComponent("a/b"); try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
    #expect(GitBranch.current(at: nested.path) == "feature/x")
}
@Test func detachedHeadShowsShortHash() throws {
    let repo = try tempDir(); defer { try? FileManager.default.removeItem(at: repo) }
    try FileManager.default.createDirectory(at: repo.appendingPathComponent(".git"), withIntermediateDirectories: true)
    try "0123456789abcdef0123456789abcdef01234567\n".write(to: repo.appendingPathComponent(".git/HEAD"), atomically: true, encoding: .utf8)
    #expect(GitBranch.current(at: repo.path) == "0123456")
}
@Test func gitFilePointsToGitdir() throws {
    let root = try tempDir(); defer { try? FileManager.default.removeItem(at: root) }
    let gitdir = root.appendingPathComponent("store/wt"); try FileManager.default.createDirectory(at: gitdir, withIntermediateDirectories: true)
    try "ref: refs/heads/release\n".write(to: gitdir.appendingPathComponent("HEAD"), atomically: true, encoding: .utf8)
    let work = root.appendingPathComponent("work"); try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
    try "gitdir: \(gitdir.path)\n".write(to: work.appendingPathComponent(".git"), atomically: true, encoding: .utf8)
    #expect(GitBranch.current(at: work.path) == "release")
}
@Test func noRepoIsNil() throws {
    let dir = try tempDir(); defer { try? FileManager.default.removeItem(at: dir) }
    #expect(GitBranch.current(at: dir.path) == nil)
}
/// The search climbs folder by folder and must stop at "/". (On macOS 15,
/// `URL.deletingLastPathComponent()` turns "/" into "/..", so a URL-based climb never ended.)
@Test func parentDirectoryStopsAtRoot() {
    #expect(GitBranch.parentDirectory(of: "/a/b") == "/a")
    #expect(GitBranch.parentDirectory(of: "/a") == "/")
    #expect(GitBranch.parentDirectory(of: "/") == nil)
}
@Test func searchFromRootEnds() {
    #expect(GitBranch.gitDirectory(for: "/") == nil)
    #expect(GitBranch.current(at: "/") == nil)
}
