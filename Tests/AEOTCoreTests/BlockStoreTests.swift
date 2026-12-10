import Testing
@testable import AEOTCore

private func b(_ s: String) -> [UInt8] { Array(s.utf8) }

@Test func outputBeforeFirstPromptGoesToStartupBlock() {
    var s = BlockStore()
    _ = s.apply(.output(b("motd\r\n")), now: 0)
    _ = s.apply(.promptStart, now: 0)
    #expect(s.blocks.count == 1)
    #expect(s.blocks[0].command == nil && !s.blocks[0].isRunning)
}
@Test func echoBetweenPromptAndCommandIsDropped() {
    var s = BlockStore()
    _ = s.apply(.promptStart, now: 0)
    #expect(s.apply(.output(b("ls\r\n")), now: 0).isEmpty)
    #expect(s.blocks.isEmpty)
}
@Test func fullCommandCycle() {
    var s = BlockStore()
    _ = s.apply(.currentDirectory("/Users/z"), now: 0)
    _ = s.apply(.promptStart, now: 0)
    _ = s.apply(.commandStart(command: "ls"), now: 1.0)
    let changed = s.apply(.output(b("a  b\r\n")), now: 1.1)
    #expect(s.blocks.count == 1 && changed == [s.blocks[0].id])
    #expect(s.blocks[0].isRunning)
    _ = s.apply(.commandEnd(exitCode: 0), now: 1.25)
    let blk = s.blocks[0]
    #expect(blk.command == "ls" && blk.directory == "/Users/z")
    #expect(blk.exitCode == 0 && !blk.isFailed && !blk.isRunning)
    #expect(abs((blk.duration ?? 0) - 0.25) < 1e-9)
}
@Test func failingExitMarksFailed() {
    var s = BlockStore()
    _ = s.apply(.promptStart, now: 0)
    _ = s.apply(.commandStart(command: "false"), now: 0); _ = s.apply(.commandEnd(exitCode: 1), now: 0.1)
    #expect(s.blocks[0].isFailed)
}
@Test func blankLineOrParseErrorDoesNotShiftLabels() {
    // Empty Enter / parse error: the shell prints a new prompt without a command start.
    var s = BlockStore()
    _ = s.apply(.promptStart, now: 0)
    _ = s.apply(.promptStart, now: 0)
    _ = s.apply(.commandStart(command: "ls"), now: 0); _ = s.apply(.commandEnd(exitCode: 0), now: 0)
    _ = s.apply(.promptStart, now: 0)
    _ = s.apply(.commandStart(command: "pwd"), now: 0)
    #expect(s.blocks.map(\.command) == ["ls", "pwd"])
}
@Test func duplicateCommandStartIsIgnored() {
    var s = BlockStore()
    _ = s.apply(.promptStart, now: 0)
    _ = s.apply(.commandStart(command: "ls"), now: 0)
    _ = s.apply(.commandStart(command: nil), now: 0)
    _ = s.apply(.output(b("x\r\n")), now: 0)
    _ = s.apply(.commandEnd(exitCode: 0), now: 0)
    #expect(s.blocks.count == 1 && s.blocks[0].command == "ls" && !s.blocks[0].isRunning)
}
@Test func directoryUpdatesForNextCommand() {
    var s = BlockStore()
    _ = s.apply(.currentDirectory("/a"), now: 0)
    _ = s.apply(.promptStart, now: 0)
    _ = s.apply(.commandStart(command: "cd /b"), now: 0); _ = s.apply(.commandEnd(exitCode: 0), now: 0)
    _ = s.apply(.currentDirectory("/b"), now: 0)
    _ = s.apply(.promptStart, now: 0)
    _ = s.apply(.commandStart(command: "ls"), now: 0)
    #expect(s.blocks.map(\.directory) == ["/a", "/b"])
    #expect(s.directory == "/b")
}
@Test func clearKeepsRunningBlock() {
    var s = BlockStore()
    _ = s.apply(.promptStart, now: 0)
    _ = s.apply(.commandStart(command: "ls"), now: 0); _ = s.apply(.commandEnd(exitCode: 0), now: 0)
    _ = s.apply(.promptStart, now: 0)
    _ = s.apply(.commandStart(command: "sleep 9"), now: 0)
    s.clear()
    #expect(s.blocks.map(\.command) == ["sleep 9"])
}
@Test func capsBlockCount() {
    var s = BlockStore()
    for _ in 0..<510 {
        _ = s.apply(.promptStart, now: 0); _ = s.apply(.commandStart(command: "x"), now: 0); _ = s.apply(.commandEnd(exitCode: 0), now: 0)
    }
    #expect(s.blocks.count == 500)
}
@Test func reportsWhenACommandIsRunning() {
    var s = BlockStore()
    #expect(!s.isCommandRunning)
    _ = s.apply(.promptStart, now: 0)
    #expect(!s.isCommandRunning)
    _ = s.apply(.commandStart(command: "read x"), now: 0)
    #expect(s.isCommandRunning)
    _ = s.apply(.commandEnd(exitCode: 0), now: 0)
    #expect(!s.isCommandRunning)
}

@Test func clearDoesNotForgetThatACommandRan() {
    var s = BlockStore()
    #expect(!s.hasStartedCommand)
    _ = s.apply(.promptStart, now: 0)
    _ = s.apply(.commandStart(command: "ls"), now: 0); _ = s.apply(.commandEnd(exitCode: 0), now: 0)
    s.clear()
    #expect(s.blocks.isEmpty && s.hasStartedCommand)
}

@Test func syntaxErrorShowsAsFailedBlock() {
    var s = BlockStore()
    _ = s.apply(.promptStart, now: 0)
    _ = s.apply(.output(b("echo )")), now: 0)            // line editor echo: hidden
    _ = s.apply(.lineSubmitted(command: "echo )"), now: 1)
    let changed = s.apply(.output(b("\r\nzsh: parse error near `)'\r\n")), now: 1)
    #expect(s.blocks.count == 1 && changed == [s.blocks[0].id])
    _ = s.apply(.lineAborted(exitCode: 1), now: 1.2)
    _ = s.apply(.promptStart, now: 1.2)
    #expect(s.blocks[0].command == "echo )" && s.blocks[0].isFailed && !s.blocks[0].isRunning)
}
@Test func unfinishedLineShowsWaitingBlockThenTheRealCommand() {
    var s = BlockStore()
    _ = s.apply(.promptStart, now: 0)
    _ = s.apply(.lineSubmitted(command: "echo \"hello"), now: 0)
    _ = s.apply(.output(b("\r\ndquote> ")), now: 0)
    #expect(s.blocks.count == 1 && s.blocks[0].isAwaitingInput)
    _ = s.apply(.lineSubmitted(command: "world\""), now: 1)
    _ = s.apply(.commandStart(command: "echo \"hello\nworld\""), now: 1)
    #expect(s.blocks.count == 1 && s.blocks[0].command == "echo \"hello\nworld\"" && s.blocks[0].isRunning)
}
@Test func normalCommandDoesNotLeaveASubmittedBlock() {
    var s = BlockStore()
    _ = s.apply(.promptStart, now: 0)
    _ = s.apply(.lineSubmitted(command: "ls"), now: 0)
    _ = s.apply(.output(b("\r\n")), now: 0)
    _ = s.apply(.commandStart(command: "ls"), now: 0)
    _ = s.apply(.output(b("a\r\n")), now: 0)
    _ = s.apply(.commandEnd(exitCode: 0), now: 0)
    #expect(s.blocks.map(\.command) == ["ls"])
}
@Test func emptyEnterLeavesNoBlock() {
    var s = BlockStore()
    _ = s.apply(.promptStart, now: 0)
    _ = s.apply(.lineSubmitted(command: ""), now: 0)
    _ = s.apply(.output(b("\r\n")), now: 0)
    _ = s.apply(.lineAborted(exitCode: 0), now: 0)
    _ = s.apply(.promptStart, now: 0)
    #expect(s.blocks.isEmpty)
}
