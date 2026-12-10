import Foundation
import Testing
@testable import AEOTCore

private func record(_ hash: String, _ short: String, _ subject: String, _ author: String, _ time: String, _ parents: String) -> String {
    [hash, short, time, parents, author, subject].map { $0 + "\u{0}" }.joined()
}
@Test func parsesLogRecords() {
    let rec1 = record("a1b2c3d4e5", "a1b2c3d", "fix: stock sync", "Zul", "1700000000", "bbbb1111")
    let rec2 = record("ffff0000aa", "ffff000", "Merge branch 'main'", "Zul", "1700000100", "bbbb1111 cccc2222")
    let commits = GitLogParser.parse(rec1 + "\n" + rec2 + "\n")
    #expect(commits.count == 2)
    #expect(commits[0] == GitCommit(hash: "a1b2c3d4e5", shortHash: "a1b2c3d", subject: "fix: stock sync", author: "Zul",
                                    date: Date(timeIntervalSince1970: 1_700_000_000), parents: ["bbbb1111"]))
    #expect(!commits[0].isMerge && commits[1].isMerge)
    #expect(GitLogParser.parse("").isEmpty)
}
@Test func logFormatMatchesParser() {
    #expect(GitLogParser.format == "%H%x00%h%x00%ct%x00%P%x00%an%x00%s%x00")
}
@Test func subjectCannotForgeACommit() {
    // A subject full of separators stays one commit, and the hash stays the real one.
    let evil = "x\u{1e}$(touch /tmp/pwned)\u{1f}a\u{1f}FAKE\u{1f}b\u{1f}0\u{1f}"
    let commits = GitLogParser.parse(record("abcdef1234", "abcdef1", evil, "Mallory\u{1f}x", "1", "") + "\n")
    #expect(commits.count == 1)
    #expect(commits[0].hash == "abcdef1234" && commits[0].subject == evil)
    // Non-hex hashes are rejected outright.
    #expect(GitLogParser.parse(record("$(rm -rf ~)", "abc1", "s", "a", "1", "")).isEmpty)
    #expect(GitLogParser.parse(record("abcd1234", "abcd", "s", "a", "1", "zz;ls")).isEmpty)
}
@Test func detectsOperationInProgress() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("aeot-op-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    #expect(GitOperation.detect(gitDirectory: dir) == nil)
    try "x".write(to: dir.appendingPathComponent("CHERRY_PICK_HEAD"), atomically: true, encoding: .utf8)
    #expect(GitOperation.detect(gitDirectory: dir) == .cherryPick)
    try FileManager.default.removeItem(at: dir.appendingPathComponent("CHERRY_PICK_HEAD"))
    try "x".write(to: dir.appendingPathComponent("MERGE_HEAD"), atomically: true, encoding: .utf8)
    #expect(GitOperation.detect(gitDirectory: dir) == .merge)
    #expect(GitOperation.merge.command == "merge" && GitOperation.revert.title == "Revert")
}
@Test func defaultCompareBranch() {
    #expect(GitCompare.defaultBranch(current: "feat/x", candidates: ["feat/x", "develop", "main"]) == "main")
    #expect(GitCompare.defaultBranch(current: "main", candidates: ["main", "develop"]) == "develop")
    #expect(GitCompare.defaultBranch(current: "a", candidates: ["a", "b"]) == "b")
    #expect(GitCompare.defaultBranch(current: "a", candidates: ["a"]) == nil)
}
@Test func cherryPickOrderIsOldestFirst() {
    let newer = GitCommit(hash: "n", shortHash: "n", subject: "", author: "", date: Date(timeIntervalSince1970: 2), parents: [])
    let older = GitCommit(hash: "o", shortHash: "o", subject: "", author: "", date: Date(timeIntervalSince1970: 1), parents: [])
    // `git log` lists newest first; cherry-pick must apply oldest first.
    #expect(GitCompare.cherryPickOrder(selected: ["n", "o"], listedNewestFirst: [newer, older]) == ["o", "n"])
}
@Test func leftRightLogIsSplitBySide() {
    func rec(_ mark: String, _ hash: String, _ subject: String) -> String {
        [mark, hash, String(hash.prefix(7)), "1700000000", "", "Zul", subject].map { $0 + "\u{0}" }.joined()
    }
    let out = rec("<", "aaaa1111", "mine 1") + "\n" + rec(">", "bbbb2222", "theirs 1") + "\n"
        + rec(">", "cccc3333", "theirs 2") + "\n" + rec("=", "dddd4444", "same patch") + "\n"
    let sides = GitLogParser.parseSides(out, limit: 200)
    #expect(sides.left.map(\.subject) == ["mine 1"])
    #expect(sides.right.map(\.subject) == ["theirs 1", "theirs 2"])
    #expect(GitLogParser.parseSides(out, limit: 1).right.map(\.subject) == ["theirs 1"])
    #expect(GitLogParser.markedFormat == "%m%x00" + GitLogParser.format)
}
