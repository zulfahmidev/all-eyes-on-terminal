import Testing
@testable import AEOTCore

private func done(_ key: String, _ v: Int) -> TabLogEntry { TabLogEntry(key: key, version: v, isRunning: false) }
private func running(_ key: String, _ v: Int) -> TabLogEntry { TabLogEntry(key: key, version: v, isRunning: true) }

@Test func finishedBlockWrittenOnce() {
    var p = TabLogPlanner()
    let first = p.plan([done("a", 1)], now: 0, flush: false)
    #expect(first.write == ["a"] && first.index == ["a"])
    let again = p.plan([done("a", 1)], now: 1, flush: false)
    #expect(again.write.isEmpty && again.index == nil)
}

@Test func runningBlockWaitsTenSeconds() {
    var p = TabLogPlanner()
    #expect(p.plan([running("r", 1)], now: 0, flush: false).write.isEmpty)
    #expect(p.plan([running("r", 2)], now: 5, flush: false).write.isEmpty)
    #expect(p.plan([running("r", 3)], now: 10, flush: false).write == ["r"])
    #expect(p.plan([running("r", 3)], now: 12, flush: false).write.isEmpty)
    // Paced from the last write (t=10), not from the change.
    #expect(p.plan([running("r", 4)], now: 15, flush: false).write.isEmpty)
    #expect(p.plan([running("r", 4)], now: 20, flush: false).write == ["r"])
}

@Test func flushWritesRunningAtOnce() {
    var p = TabLogPlanner()
    #expect(p.plan([running("r", 2)], now: 1, flush: true).write == ["r"])
}

@Test func clearChangesIndex() {
    var p = TabLogPlanner()
    _ = p.plan([done("a", 1), done("b", 1)], now: 0, flush: false)
    let after = p.plan([done("b", 1)], now: 1, flush: false)
    #expect(after.write.isEmpty && after.index == ["b"])
}

@Test func finishingWritesFinalVersion() {
    var p = TabLogPlanner()
    _ = p.plan([running("r", 1)], now: 0, flush: false)
    #expect(p.plan([running("r", 5)], now: 10, flush: false).write == ["r"])
    #expect(p.plan([done("r", 6)], now: 11, flush: false).write == ["r"])
}

@Test func indexWaitsForItsFirstWrittenBlock() {
    // A running block not written yet isn't listed: the index never names a missing file.
    var p = TabLogPlanner()
    let r = p.plan([done("a", 1), running("r", 1)], now: 0, flush: false)
    #expect(r.write == ["a"] && r.index == ["a"])
    let later = p.plan([done("a", 1), running("r", 2)], now: 10, flush: false)
    #expect(later.write == ["r"] && later.index == ["a", "r"])
}

@Test func restoredBlocksAreNotRewritten() {
    var p = TabLogPlanner()
    p.assumeWritten([done("a", 1), done("b", 1)])
    let r = p.plan([done("a", 1), done("b", 1)], now: 0, flush: true)
    #expect(r.write.isEmpty && r.index == nil)
    #expect(p.plan([done("a", 1), done("b", 1), done("c", 1)], now: 1, flush: false).index == ["a", "b", "c"])
}

@Test func tabWithNothingSavedWritesNoIndex() {
    var p = TabLogPlanner()
    #expect(p.plan([], now: 0, flush: true).index == nil)
    #expect(p.plan([running("r", 1)], now: 1, flush: false).index == nil)
}

@Test func waitsForRestoredBlocksBeforeWriting() {
    // New output before the saved blocks are loaded must not rewrite the index (that would
    // delete the saved block files).
    var p = TabLogPlanner()
    p.beginRestore()
    let early = p.plan([done("new", 1)], now: 0, flush: true)
    #expect(early.write.isEmpty && early.index == nil)
    p.assumeWritten([done("old", 1)])
    let after = p.plan([done("old", 1), done("new", 1)], now: 1, flush: false)
    #expect(after.write == ["new"] && after.index == ["old", "new"])
}

@Test func excludedBlocksAreNeverWritten() {
    // Save As: blocks from before belong to the old workspace; the new log starts empty.
    var p = TabLogPlanner()
    p.exclude(["old", "running"])
    let first = p.plan([TabLogEntry(key: "old", version: 1, isRunning: false),
                        TabLogEntry(key: "running", version: 1, isRunning: true)], now: 0, flush: true)
    #expect(first.write.isEmpty && first.index == nil)
    let next = p.plan([TabLogEntry(key: "old", version: 1, isRunning: false),
                       TabLogEntry(key: "running", version: 2, isRunning: false),
                       TabLogEntry(key: "new", version: 1, isRunning: false)], now: 1, flush: false)
    #expect(next.write == ["new"])
    #expect(next.index == ["new"])
}
