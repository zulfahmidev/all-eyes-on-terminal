import Foundation
import Testing
@testable import AEOTCore

private func run(_ text: String, _ fg: TermColor = .defaultColor, bold: Bool = false, inverse: Bool = false) -> StyledRun {
    StyledRun(text: text, fg: fg, bg: .defaultColor, bold: bold, inverse: inverse)
}

private func sample() -> SavedBlock {
    SavedBlock(key: "abc-1", command: "npm start", directory: "/tmp/x", duration: 12.5, exitCode: 1, isFailed: true,
               stopped: .quit, hiddenLineCount: 7,
               lines: [[run("red", .ansi(1)), run(" plain")], [run("rgb", .rgb(10, 20, 30))], [run("B", bold: true, inverse: true)]])
}

/// The JSON of a valid block, as a mutable dictionary.
private func json(_ block: SavedBlock = sample()) throws -> [String: Any] {
    try JSONSerialization.jsonObject(with: try SavedBlockCodec.encode(block)) as! [String: Any]
}

private func data(_ object: [String: Any]) throws -> Data { try JSONSerialization.data(withJSONObject: object) }

@Test func roundTripKeepsTextStylesAndMetadata() throws {
    let block = sample()
    #expect(SavedBlockCodec.decode(try SavedBlockCodec.encode(block)) == block)
}

@Test func sharedStylesAreStoredOnce() throws {
    var block = sample()
    block.lines = Array(repeating: [run("same")], count: 100)
    let styles = try json(block)["styles"] as? [Any]
    #expect(styles?.count == 1)
}

@Test func emptyLinesSurvive() throws {
    var block = sample()
    block.lines = [[], [run("a")], []]
    #expect(SavedBlockCodec.decode(try SavedBlockCodec.encode(block))?.lines == block.lines)
}

@Test func rejectsHostileFiles() throws {
    #expect(SavedBlockCodec.decode(Data("not json".utf8)) == nil)

    var o = try json(); o["v"] = 2
    #expect(SavedBlockCodec.decode(try data(o)) == nil)

    o = try json(); o["lines"] = [[["x", 5]]]
    #expect(SavedBlockCodec.decode(try data(o)) == nil)

    o = try json(); o["lines"] = Array(repeating: [["x", 0]], count: 1001)
    #expect(SavedBlockCodec.decode(try data(o)) == nil)


    o = try json(); let style = (o["styles"] as! [Any])[0]; o["styles"] = Array(repeating: style, count: 257)
    #expect(SavedBlockCodec.decode(try data(o)) == nil)

    o = try json(); var s = (o["styles"] as! [[String: Any]])[0]; s["fg"] = [300]; o["styles"] = [s]
    o["lines"] = [[["x", 0]]]
    #expect(SavedBlockCodec.decode(try data(o)) == nil)

    o = try json(); o["hidden"] = -1
    #expect(SavedBlockCodec.decode(try data(o)) == nil)

    let big = Data(count: SavedBlockLimits.maxFileBytes + 1)
    #expect(SavedBlockCodec.decode(big) == nil)
}

@Test func overlongLineIsCutNotDropped() throws {
    // One huge row (e.g. stacked combining marks) must not cost the whole block.
    var o = try json()
    o["lines"] = [[["ab", 0], [String(repeating: "x", count: 5000), 0], ["tail", 0]], [["next", 0]]]
    let block = try #require(SavedBlockCodec.decode(try data(o)))
    #expect(block.lines.count == 2)
    #expect(block.lines[0].map(\.text).joined().utf16.count == SavedBlockLimits.maxLineLength)
    #expect(block.lines[0].map(\.text).joined().hasPrefix("abxxx"))
    #expect(block.lines[1].map(\.text).joined() == "next")
}

@Test func everyStopReasonRoundTrips() throws {
    for reason in [StopReason.quit, .workspaceClosed, .windowClosed] {
        var block = sample()
        block.stopped = reason
        #expect(SavedBlockCodec.decode(try SavedBlockCodec.encode(block))?.stopped == reason)
    }
}

@Test func continuationsRoundTrip() throws {
    var block = sample()
    block.continues = [false, true, false]
    #expect(SavedBlockCodec.decode(try SavedBlockCodec.encode(block))?.continues == [false, true, false])
}

@Test func blockWithoutContinuationsHasNoneAfterLoading() throws {
    // Files written before soft wraps were saved have no "wrap" key.
    var o = try json()
    o.removeValue(forKey: "wrap")
    #expect(SavedBlockCodec.decode(try data(o))?.continues == [false, false, false])
}

@Test func hostileContinuationsAreIgnored() throws {
    // Out-of-range, negative or huge indices: the lines load, the bad flags don't.
    for bad: Any in [[-1], [3], [99_999], [Int.max], ["x"], [1, 1, 1]] {
        var o = try json()
        o["wrap"] = bad
        let block = SavedBlockCodec.decode(try data(o))
        #expect(block?.lines.count == 3)
        if let flags = block?.continues { #expect(flags.count == 3) }
    }
    var o = try json()
    o["wrap"] = Array(repeating: 1, count: 5000)
    #expect(SavedBlockCodec.decode(try data(o))?.continues.count == 3)
}
