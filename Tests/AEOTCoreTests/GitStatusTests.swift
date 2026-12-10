import Foundation
import Testing
@testable import AEOTCore

@Test func parsesPorcelainV2() {
    let out = [
        "# branch.oid 1234", "# branch.head feat/x", "# branch.upstream origin/feat/x", "# branch.ab +2 -1",
        "1 M. N... 100644 100644 100644 a b src/staged.ts",
        "1 .M N... 100644 100644 100644 a b src/changed.ts",
        "1 MM N... 100644 100644 100644 a b both.ts",
        "1 D. N... 100644 000000 000000 a b gone.ts",
        "2 R. N... 100644 100644 100644 a b R100 new name.ts", "old name.ts",
        "u UU N... 100644 100644 100644 100644 a b c conflict.ts",
        "? new file.txt",
    ].joined(separator: "\0") + "\0"
    let s = GitStatusParser.parse(out)
    #expect(s.branch == "feat/x" && s.upstream == "origin/feat/x" && s.ahead == 2 && s.behind == 1)
    #expect(s.staged.map(\.path) == ["src/staged.ts", "both.ts", "gone.ts", "new name.ts"])
    #expect(s.staged.map(\.code) == ["M", "M", "D", "R"])
    #expect(s.staged.last?.originalPath == "old name.ts")
    #expect(s.unstaged.map(\.path) == ["src/changed.ts", "both.ts", "conflict.ts"])
    #expect(s.unstaged.last?.code == "U")
    #expect(s.untracked.map(\.path) == ["new file.txt"])
    #expect(!s.isClean)
}
@Test func cleanRepoWithoutUpstream() {
    let s = GitStatusParser.parse("# branch.oid abc\0# branch.head main\0")
    #expect(s.branch == "main" && s.upstream == nil && s.ahead == 0 && s.isClean)
}
@Test func detachedHead() {
    let s = GitStatusParser.parse("# branch.oid 0123456789abcdef\0# branch.head (detached)\0")
    #expect(s.branch == nil && s.headOID == "0123456789abcdef")
}
@Test func gitLocatorPrefersRealGit() {
    let exists: (String) -> Bool = { ["/opt/homebrew/bin/git", "/usr/bin/git"].contains($0) }
    #expect(GitLocator.find(path: "/opt/homebrew/bin:/usr/bin", developerDir: nil, fileExists: exists) == "/opt/homebrew/bin/git")
    // /usr/bin/git is only a stub unless developer tools are installed.
    #expect(GitLocator.find(path: "/usr/bin", developerDir: nil, fileExists: { $0 == "/usr/bin/git" }) == nil)
    #expect(GitLocator.find(path: "/usr/bin", developerDir: "/Library/Developer/CommandLineTools",
                            fileExists: { $0 == "/usr/bin/git" || $0 == "/Library/Developer/CommandLineTools/usr/bin/git" }) == "/usr/bin/git")
}
