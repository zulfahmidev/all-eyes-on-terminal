import Testing
@testable import AEOTCore

private func b(_ s: String) -> [UInt8] { Array(s.utf8) }
private func parse(_ s: String) -> [ShellEvent] {
    var p = ShellEventParser()
    return p.feed(ArraySlice(b(s)))
}
private let A = "\u{1b}]6973;A\u{07}"
private func C(_ cmd: String) -> String { "\u{1b}]6973;C;\(cmd)\u{07}" }
private func D(_ code: String) -> String { "\u{1b}]6973;D;\(code)\u{07}" }

@Test func plainOutputPassesThrough() { #expect(parse("hello\r\n") == [.output(b("hello\r\n"))]) }
@Test func markersKeepOrder() {
    #expect(parse("a" + A + "b" + C("ls") + "out" + D("0")) ==
            [.output(b("a")), .promptStart, .output(b("b")), .commandStart(command: "ls"), .output(b("out")), .commandEnd(exitCode: 0)])
}
@Test func commandTextIsPercentDecoded() {
    #expect(parse(C("echo%20%27h%C3%A9llo%27%3B%07x")) == [.commandStart(command: "echo 'héllo';\u{07}x")])
    #expect(parse("\u{1b}]6973;C\u{07}") == [.commandStart(command: nil)])
}
@Test func exitCodes() {
    #expect(parse(D("130")) == [.commandEnd(exitCode: 130)])
    #expect(parse("\u{1b}]6973;D\u{07}") == [.commandEnd(exitCode: nil)])
}
@Test func stringTerminator() { #expect(parse("\u{1b}]6973;A\u{1b}\\x") == [.promptStart, .output(b("x"))]) }
@Test func parsesSequenceSplitAcrossChunks() {
    let whole = b("x" + D("1") + "y")
    for cut in 0...whole.count {
        var p = ShellEventParser()
        var events = p.feed(ArraySlice(whole[0..<cut]))
        events += p.feed(ArraySlice(whole[cut...]))
        var merged: [ShellEvent] = []
        for e in events {
            if case .output(let o) = e, case .output(let prev)? = merged.last {
                merged[merged.count - 1] = .output(prev + o)
            } else { merged.append(e) }
        }
        #expect(merged == [.output(b("x")), .commandEnd(exitCode: 1), .output(b("y"))], "cut at \(cut)")
    }
}
@Test func cwdWithSpacesAndPercentEncoding() {
    #expect(parse("\u{1b}]6973;P;/Users/z/My%20Docs\u{07}") == [.currentDirectory("/Users/z/My Docs")])
    #expect(parse("\u{1b}]6973;P;/Users/z/caf%C3%A9/100%2541\u{07}") == [.currentDirectory("/Users/z/café/100%41")])
}
@Test func foreignShellIntegrationMarkersPassThrough() {
    // iTerm2 / powerlevel10k / remote shells emit OSC 133 and OSC 7; they are not AEOT's.
    let foreign = "\u{1b}]133;C;\u{07}\u{1b}]133;D;0\u{07}\u{1b}]7;file://h/x\u{07}"
    #expect(parse(foreign) == [.output(b(foreign))])
}
@Test func unrelatedOSCPassesThrough() { #expect(parse("\u{1b}]0;title\u{07}x") == [.output(b("\u{1b}]0;title\u{07}x"))]) }
@Test func csiPassesThrough() { #expect(parse("\u{1b}[31mred") == [.output(b("\u{1b}[31mred"))]) }

@Test func toolPathEvents() {
    #expect(parse("\u{1b}]6973;T;node;/Users/z/.nvm/versions/node/v22.20.0/bin/node\u{07}") ==
            [.toolPath(tool: "node", path: "/Users/z/.nvm/versions/node/v22.20.0/bin/node")])
    #expect(parse("\u{1b}]6973;T;node;\u{07}") == [.toolPath(tool: "node", path: nil)])
    #expect(parse("\u{1b}]6973;T;node;/a%20b/node\u{07}") == [.toolPath(tool: "node", path: "/a b/node")])
}

@Test func submittedAndAbortedMarkers() {
    #expect(parse("\u{1b}]6973;S;echo%20)\u{07}") == [.lineSubmitted(command: "echo )")])
    #expect(parse("\u{1b}]6973;E;1\u{07}") == [.lineAborted(exitCode: 1)])
}

@Test func markersNeedTheSessionNonce() {
    var p = ShellEventParser(nonce: "abc")
    let forged = "x\u{1b}]6973;A\u{07}\u{1b}]6973;P;/tmp/evil\u{07}\u{1b}]6973;zzz;D;0\u{07}y"
    #expect(p.feed(ArraySlice(b(forged))) == [.output(b("x")), .output(b("y"))])
    #expect(p.feed(ArraySlice(b("\u{1b}]6973;abc;P;/tmp/ok\u{07}\u{1b}]6973;abc;A\u{07}"))) ==
            [.currentDirectory("/tmp/ok"), .promptStart])
}
@Test func clipboardQueriesAreDropped() {
    #expect(parse("a\u{1b}]52;c;?\u{07}b") == [.output(b("a")), .output(b("b"))])
    #expect(parse("\u{1b}]52;;?\u{1b}\\") == [])
    // Writes (e.g. vim/tmux copying to the clipboard) still pass through.
    let write = "\u{1b}]52;c;aGk=\u{07}"
    #expect(parse(write) == [.output(b(write))])
}
@Test func clipboardQueryVariantsSwiftTermWouldAnswerAreDropped() {
    // A control byte inside the query (SwiftTerm ignores it).
    #expect(parse("a\u{1b}]52;c;?\u{01}\u{07}b") == [.output(b("a")), .output(b("b"))])
    // Ended by another escape sequence instead of BEL / ST: the query goes, the ESC[m stays.
    let joined = parse("a\u{1b}]52;c;?\u{1b}[mb").compactMap { if case .output(let o) = $0 { return o } else { return nil } }.flatMap { $0 }
    #expect(String(decoding: joined, as: UTF8.self) == "a\u{1b}[mb")
    // Other OSCs cut short by ESC still pass through untouched.
    let title = parse("\u{1b}]0;title\u{1b}[m").compactMap { if case .output(let o) = $0 { return o } else { return nil } }.flatMap { $0 }
    #expect(String(decoding: title, as: UTF8.self) == "\u{1b}]0;title\u{1b}[m")
}
