import Foundation
import Testing
@testable import AEOTCore

@Test func historySuggestsFrequentCommandInThisFolderFirst() {
    var h = CommandHistory()
    h.record("npm install", directory: "/p/api", at: 1)
    h.record("npx gulp", directory: "/p/api", at: 2)
    h.record("npx gulp", directory: "/p/api", at: 3)
    h.record("npm run build", directory: "/p/web", at: 10)
    #expect(h.suggestion(for: "n", directory: "/p/api") == "npx gulp")
    #expect(h.suggestion(for: "npm r", directory: "/p/api") == "npm run build")   // falls back to other folders
    #expect(h.suggestion(for: "npx gulp", directory: "/p/api") == nil)            // nothing to add
    #expect(h.suggestion(for: "", directory: "/p/api") == nil)
}
@Test func recencyBreaksTies() {
    var h = CommandHistory()
    h.record("git status", directory: "/p", at: 1)
    h.record("git stash", directory: "/p", at: 5)
    #expect(h.suggestion(for: "git st", directory: "/p") == "git stash")
}
@Test func historyIsCapped() {
    var h = CommandHistory()
    for i in 0..<350 { h.record("cmd \(i)", directory: "/p", at: Double(i)) }
    #expect(h.count(in: "/p") == CommandHistory.maxPerDirectory)
    #expect(h.suggestion(for: "cmd 349", directory: "/p") == nil)
    #expect(h.suggestion(for: "cmd 34", directory: "/p") == "cmd 349")
}
@Test func historyRoundTripsAsJSON() throws {
    var h = CommandHistory()
    h.record("ls -la", directory: "/p", at: 1)
    let back = try JSONDecoder().decode(CommandHistory.self, from: JSONEncoder().encode(h))
    #expect(back.suggestion(for: "ls", directory: "/p") == "ls -la")
}

private let tree: [String: [PathEntry]] = [
    "/p": [PathEntry(name: ".env", isDirectory: false), PathEntry(name: "api-core", isDirectory: true),
           PathEntry(name: "api-gateway", isDirectory: true), PathEntry(name: "apidoc.md", isDirectory: false),
           PathEntry(name: "my file.txt", isDirectory: false), PathEntry(name: "package.json", isDirectory: false),
           PathEntry(name: "web", isDirectory: true)],
    "/p/api-core": [PathEntry(name: "scripts", isDirectory: true), PathEntry(name: "server.js", isDirectory: false),
                    PathEntry(name: "src", isDirectory: true)],
    "/Users/z": [PathEntry(name: "Documents", isDirectory: true), PathEntry(name: "notes.txt", isDirectory: false)],
]
private func list(_ dir: String) -> [PathEntry]? { tree[dir] }

@Test func cdCompletesSubfolders() {
    #expect(PathCompletion.suggestion(for: "cd api", cwd: "/p", home: "/Users/z", list: list) == "cd api-core")
    #expect(PathCompletion.suggestion(for: "cd api-core/sr", cwd: "/p", home: "/Users/z", list: list) == "cd api-core/src")
    #expect(PathCompletion.suggestion(for: "cd ~/Doc", cwd: "/p", home: "/Users/z", list: list) == "cd ~/Documents")
    #expect(PathCompletion.suggestion(for: "cd /p/we", cwd: "/x", home: "/Users/z", list: list) == "cd /p/web")
    #expect(PathCompletion.suggestion(for: "cd web", cwd: "/p", home: "/Users/z", list: list) == nil)   // already complete
    #expect(PathCompletion.suggestion(for: "cd zzz", cwd: "/p", home: "/Users/z", list: list) == nil)
    #expect(PathCompletion.suggestion(for: "cd 'api", cwd: "/p", home: "/Users/z", list: list) == nil)  // quoted: leave alone
}
@Test func engineCombinesHistoryThenPaths() {
    var h = CommandHistory()
    h.record("cd api-gateway", directory: "/p", at: 1)
    #expect(Autocomplete.suggestion(for: "cd api", directory: "/p", home: "/Users/z", history: h, list: list) == "cd api-gateway")
    #expect(Autocomplete.suggestion(for: "cd api-c", directory: "/p", home: "/Users/z", history: h, list: list) == "cd api-core")
    #expect(Autocomplete.suggestion(for: "echo\nx", directory: "/p", home: "/Users/z", history: h, list: list) == nil)
}

@Test func fileCommandsCompleteFilesAndFolders() {
    func s(_ t: String) -> String? { PathCompletion.suggestion(for: t, cwd: "/p", home: "/Users/z", list: list) }
    #expect(s("cat pack") == "cat package.json")
    #expect(s("nano api-core/ser") == "nano api-core/server.js")
    #expect(s("vim api-core/sc") == "vim api-core/scripts/")       // folders end with "/"
    #expect(s("ls api") == "ls api-core/")
    #expect(s("rm -rf api-core/sr") == "rm -rf api-core/src/")
    #expect(s("sudo rm pack") == "sudo rm package.json")
    #expect(s("code ~/no") == "code ~/notes.txt")
    #expect(s("cd ap") == "cd api-core")                           // cd: folders only, no "/"
    #expect(s("cd apid") == nil)
}
@Test func pathCompletionSkipsNonPathsAndHidden() {
    func s(_ t: String) -> String? { PathCompletion.suggestion(for: t, cwd: "/p", home: "/Users/z", list: list) }
    #expect(s("cat .e") == "cat .env")                             // hidden only when asked for
    #expect(s("cat ") == nil && s("cat") == nil && s("pack") == nil)
    #expect(s("rm -r") == nil)                                     // options
    #expect(s("npm run pack") == nil && s("git checkout we") == nil && s("nvm use we") == nil)
    #expect(s("git add pack") == "git add package.json")
    #expect(s("cat my") == nil)                                    // a name with a space
    #expect(s("cat $HOME/no") == nil && s("cat ~root/x") == nil)
}

@Test func hostileFileNamesAreNeverSuggested() {
    let hostile: [String: [PathEntry]] = ["/h": ["notes\rrm", "a\u{202E}txt.sh", "b\u{2028}x", "c\u{1b}[2J", "d!x", "~e", "e\u{85}f", "safe.txt"]
        .map { PathEntry(name: $0, isDirectory: false) }]
    func s(_ t: String) -> String? { PathCompletion.suggestion(for: t, cwd: "/h", home: "/u", list: { hostile[$0] }) }
    for prefix in ["n", "a", "b", "c", "d", "e"] { #expect(s("cat " + prefix) == nil, "\(prefix)") }
    #expect(s("cat sa") == "cat safe.txt")
}

@Test func historySearchShowsThisFolderFirstThenOthers() {
    var h = CommandHistory()
    h.record("npx gulp test --file api/order.js", directory: "/api", at: 1)
    h.record("npx gulp test --file api/order.js", directory: "/api", at: 2)
    h.record("npx gulp", directory: "/api", at: 3)
    h.record("npx gulp build", directory: "/web", at: 4)
    h.record("npx gulp build", directory: "/web", at: 5)
    h.record("npx gulp build", directory: "/lib", at: 6)
    h.record("npx gulp", directory: "/web", at: 7)
    h.record("ls", directory: "/api", at: 8)
    let r = h.search("GULP", directory: "/api")
    #expect(r.here.map(\.command) == ["npx gulp test --file api/order.js", "npx gulp"])
    #expect(r.here.first?.count == 2)
    // "npx gulp" is already listed for this folder; build is merged across folders.
    #expect(r.elsewhere == [HistoryItem(command: "npx gulp build", count: 3, directory: "/web")])
    #expect(h.search("gulp order", directory: "/api").here.map(\.command) == ["npx gulp test --file api/order.js"])
    #expect(h.search("", directory: "/api").here.count == 3)
}
