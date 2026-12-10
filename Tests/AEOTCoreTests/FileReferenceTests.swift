import Foundation
import Testing
@testable import AEOTCore

@Test func findsPathLineColumnUnderTheClick() {
    let line = "    at Object.<anonymous> (/Users/me/app/src/product.js:123:12)"
    let i = (line as NSString).range(of: "product").location
    #expect(FileReference.find(in: line, at: i) == FileReference(path: "/Users/me/app/src/product.js", line: 123, column: 12))
    #expect(FileReference.find(in: line, at: 2) == nil)  // whitespace
}
@Test func parsesCommonForms() {
    #expect(FileReference.parse("product.js:123:12") == FileReference(path: "product.js", line: 123, column: 12))
    #expect(FileReference.parse("src/a.ts:7") == FileReference(path: "src/a.ts", line: 7))
    #expect(FileReference.parse("src/a.ts:7:") == FileReference(path: "src/a.ts", line: 7))
    #expect(FileReference.parse("./README.md.") == FileReference(path: "./README.md"))
    #expect(FileReference.parse("file:///tmp/x.log:3") == FileReference(path: "/tmp/x.log", line: 3))
    #expect(FileReference.parse("~/notes.txt") == FileReference(path: "~/notes.txt"))
}
@Test func ignoresNonFiles() {
    for token in ["https://example.com/a.js:1:2", "webpack:///./src/a.js", "error:12", "12:34", ".", "..", "abc", "a\u{1b}b.js"] {
        #expect(FileReference.parse(token) == nil, "\(token)")
    }
}
@Test func resolvesRelativeToTheBlockFolderAndHome() {
    let r = FileReference(path: "src/../lib/x.js")
    #expect(r.resolved(in: "/w/app", home: "/Users/me") == "/w/app/lib/x.js")
    #expect(FileReference(path: "~/a.txt").resolved(in: "/w", home: "/Users/me") == "/Users/me/a.txt")
    #expect(FileReference(path: "/etc/hosts").resolved(in: "/w", home: "/h") == "/etc/hosts")
}
@Test func insertTextDropsControlAndBidiCharacters() {
    let hostile = "echo safe\u{1b}[2K\u{7}\r\nrm -rf x\u{202E}txt.exe\u{2066}\tdone\u{0}\n\n"
    #expect(InsertText.clean(hostile) == "echo safe[2K\nrm -rf xtxt.exe done")
    #expect(InsertText.clean("  npm run dev \n") == "npm run dev")
}

@Test func webLinksUnderTheClick() {
    let line = "  ➜  Local:   http://localhost:3000/, docs at (https://example.com/a?b=1)."
    let at = { (s: String) in (line as NSString).range(of: s).location }
    #expect(FileReference.webLink(in: line, at: at("localhost"))?.absoluteString == "http://localhost:3000/")
    #expect(FileReference.webLink(in: line, at: at("example"))?.absoluteString == "https://example.com/a?b=1")
    #expect(FileReference.webLink(in: line, at: at("Local")) == nil)
}
@Test func onlyHttpLinksAreWebLinks() {
    for bad in ["file:///etc/passwd", "javascript:alert(1)", "ssh://host", "http://", "vscode://file/x", "x-man-page://ls"] {
        #expect(FileReference.webLink(in: bad, at: 1) == nil, "\(bad)")
    }
}
