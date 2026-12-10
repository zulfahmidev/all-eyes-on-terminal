import Testing
@testable import AEOTCore

private func texts(_ s: BlockScreen) -> [String] { s.lines.map { $0.map(\.text).joined() } }

@Test func plainTwoLines() {
    let s = BlockScreen(cols: 40); s.feed(Array("one\r\ntwo\r\n".utf8))
    #expect(texts(s) == ["one", "two"])
}
@Test func colorRuns() {
    let s = BlockScreen(cols: 40); s.feed(Array("\u{1b}[31mred\u{1b}[0m plain\r\n".utf8))
    let line = s.lines[0]
    #expect(line.count == 2)
    #expect(line[0].text == "red" && line[0].fg == .ansi(1))
    #expect(line[1].text == " plain" && line[1].fg == .defaultColor)
}
@Test func boldAndTrueColor() {
    let s = BlockScreen(cols: 40); s.feed(Array("\u{1b}[1;38;2;10;20;30mX\u{1b}[0m\r\n".utf8))
    #expect(s.lines[0][0].bold && s.lines[0][0].fg == .rgb(10, 20, 30))
}
@Test func carriageReturnOverwrites() {
    let s = BlockScreen(cols: 40); s.feed(Array("10%\r50%\r100%\r\n".utf8))
    #expect(texts(s) == ["100%"])
}
@Test func keepsLineWithoutTrailingNewline() {
    let s = BlockScreen(cols: 40); s.feed(Array("a\r\nno-newline".utf8))
    #expect(texts(s) == ["a", "no-newline"])
}
@Test func trailingEmptyLinesTrimmed() {
    let s = BlockScreen(cols: 40); s.feed(Array("a\r\n\r\n\r\n".utf8))
    #expect(texts(s) == ["a"])
}
@Test func keepsScrollback() {
    let s = BlockScreen(cols: 40)
    s.feed(Array((1...120).map { "line \($0)\r\n" }.joined().utf8))
    let t = texts(s)
    #expect(t.count == 120 && t.first == "line 1" && t.last == "line 120")
}
@Test func emptyScreenHasNoLines() { #expect(BlockScreen(cols: 40).lines.isEmpty) }

@Test func limitReturnsOnlyTheLastLines() {
    let s = BlockScreen(cols: 40)
    s.feed(Array((1...120).map { "line \($0)\r\n" }.joined().utf8))
    let (lines, _, total) = s.lines(limit: 10)
    #expect(total == 120)
    #expect(lines.map { $0.map(\.text).joined() } == (111...120).map { "line \($0)" })
}

@Test func scrollbackIsBoundedButCounted() {
    let s = BlockScreen(cols: 40, scrollback: 100)
    s.feed(Array((1...500).map { "line \($0)\r\n" }.joined().utf8))
    let (lines, _, total) = s.lines(limit: 1000)
    #expect(total == 500)
    #expect(lines.count <= 150 && lines.last.map { $0.map(\.text).joined() } == "line 500")
}
@Test func blankCellsWithBackgroundAreKept() {
    let s = BlockScreen(cols: 20); s.feed(Array("a\u{1b}[41m  \u{1b}[0m\r\n".utf8))
    #expect(s.lines[0].map(\.text).joined() == "a  ")
    #expect(s.lines[0].count == 2 && s.lines[0][1].bg == .ansi(1))
}
@Test func rendererFreezesFinishedBlocks() {
    let r = BlockRenderer(scrollback: 100)
    r.feed(1, Array("one\r\n".utf8), cols: 40)
    r.feed(2, Array("two\r\n".utf8), cols: 40)
    #expect(r.render([1, 2], limit: 10)[1]?.lines.first?.first?.text == "one")
    r.retain(live: [1, 2], finished: [1])
    #expect(r.emulatorCount == 1)
    // Late bytes for a frozen block are ignored instead of starting an empty screen.
    r.feed(1, Array("late".utf8), cols: 40)
    #expect(r.render([1], limit: 10).isEmpty && r.emulatorCount == 1)
    r.retain(live: [], finished: [])
    #expect(r.emulatorCount == 0)
}
@Test func keepsEmojiAndCombiningCharacters() {
    // SwiftTerm stores these in a side table: they must not turn into spaces.
    for text in ["a🚀b", "สินค้า", "परीक्षण", "e\u{301}x", "👍🏽 ok"] {
        let s = BlockScreen(cols: 40); s.feed(Array("\(text)\r\n".utf8))
        #expect(texts(s) == [text])
    }
}

// MARK: Soft wraps (a long line split at the terminal width)

@Test func longLineMarksItsContinuations() {
    let s = BlockScreen(cols: 10)
    s.feed(Array("0123456789abcdefghijKLM\r\nnext\r\n".utf8))
    let r = s.lines(limit: 100)
    #expect(r.lines.map { $0.map(\.text).joined() } == ["0123456789", "abcdefghij", "KLM", "next"])
    #expect(r.continues == [false, true, true, false])
}
@Test func lineExactlyAsWideAsTheTerminalIsNotAContinuation() {
    let s = BlockScreen(cols: 10)
    s.feed(Array("0123456789\r\nnext\r\n".utf8))
    #expect(s.lines(limit: 100).continues == [false, false])
}
@Test func spaceAtTheWrapPointIsKept() {
    // "hello" + 5 spaces fill the first row: joining the rows must keep the spaces.
    let s = BlockScreen(cols: 10)
    s.feed(Array("hello     world\r\n".utf8))
    let r = s.lines(limit: 100)
    #expect(r.lines.map { $0.map(\.text).joined() } == ["hello     ", "world"])
    #expect(r.continues == [false, true])
}
@Test func limitKeepsContinuationsAligned() {
    let s = BlockScreen(cols: 10)
    s.feed(Array("0123456789abcdefghijKLM\r\n".utf8))
    let r = s.lines(limit: 2)
    #expect(r.lines.count == 2 && r.continues == [true, true] && r.total == 3)
}
