import Foundation
import Testing
@testable import AEOTCore

private func block(_ i: Int, lines: Int) -> BlockContext {
    BlockContext(command: String(format: "c-%02d", i), exitCode: 0, duration: 1, directory: "/w",
                 lines: (1...lines).map { "b\(i)-l\($0)" })
}
private func total(_ r: AIRequest) -> Int { r.system.count + r.messages.reduce(0) { $0 + $1.text.count } }

@Test func blocksKeepLast120LinesAnd20Newest() {
    let blocks = (1...25).map { block($0, lines: 200) }
    let r = ChatPrompt.build(folder: "/w", branch: "main", recent: blocks, attached: [], history: [], question: "why?",
                             budget: 1_000_000)
    let text = r.messages.last!.text
    #expect(!text.contains("$ c-05") && text.contains("$ c-06") && text.contains("$ c-25"))
    #expect(text.contains("b25-l200\n") || text.hasSuffix("b25-l200") || text.contains("b25-l200"))
    #expect(text.contains("b25-l81\n") && !text.contains("b25-l80\n"))
    #expect(text.contains("Folder: /w") && text.contains("Branch: main") && text.contains("why?"))
    #expect(r.messages.count == 1 && r.messages[0].role == .user)
}
@Test func attachedBlockIsWholeAndKeptUnderPressure() {
    let attached = block(99, lines: 300)
    let blocks = (1...10).map { block($0, lines: 200) }
    let r = ChatPrompt.build(folder: nil, branch: nil, recent: blocks + [attached], attached: [attached], history: [],
                             question: "explain", budget: 6_000)
    let text = r.messages.last!.text
    #expect(total(r) <= 6_000)
    #expect(text.contains("b99-l300"))
    // Old blocks go first; the attached block is not repeated among recent blocks.
    #expect(!text.contains("$ c-01"))
    #expect(text.components(separatedBy: "$ c-99").count == 2)
}
@Test func attachedBlockKeepsItsTailWhenAloneTooBig() {
    let attached = block(7, lines: 5_000)
    let r = ChatPrompt.build(folder: nil, branch: nil, recent: [], attached: [attached], history: [],
                             question: "explain", budget: 8_000)
    #expect(total(r) <= 8_000)
    #expect(r.messages.last!.text.contains("b7-l5000") && !r.messages.last!.text.contains("b7-l1\n"))
}
@Test func attachedBlockOfOneHugeLineKeepsItsEnd() {
    // Minified JSON printed as one line: trimmed from the start, not dropped whole.
    let line = String(repeating: "x", count: 20_000) + "THE-END"
    let attached = BlockContext(command: "node api.js", exitCode: 0, duration: 1, directory: "/w", lines: ["start", line])
    let r = ChatPrompt.build(folder: nil, branch: nil, recent: [], attached: [attached], history: [],
                             question: "explain", budget: 8_000)
    #expect(total(r) <= 8_000)
    #expect(r.messages.last!.text.contains("xxxxTHE-END"))
}
@Test func historyIsTrimmedOldestFirstWithinBudget() {
    let history = (0..<40).map { AIMessage(role: $0 % 2 == 0 ? .user : .assistant, text: "turn\($0) " + String(repeating: "x", count: 1_000)) }
    let r = ChatPrompt.build(folder: nil, branch: nil, recent: [], attached: [], history: history, question: "latest?",
                             budget: 10_000)
    #expect(total(r) <= 10_000)
    #expect(r.messages.last!.text.contains("latest?"))
    #expect(r.messages.contains { $0.text.hasPrefix("turn39 ") })
    #expect(!r.messages.contains { $0.text.hasPrefix("turn0 ") })
    #expect(r.messages.first?.role == .user)
}
@Test func nothingSharedSaysSoAndSendsNoOutput() {
    let r = ChatPrompt.build(folder: "/w", branch: nil, recent: [], attached: [], history: [], question: "how do I undo a commit?",
                             budget: 100_000)
    let text = r.messages.last!.text
    #expect(text.contains("No terminal output is shared"))
    #expect(!text.contains("$ "))
}
@Test func selectionAloneIsSentWithoutBlocks() {
    let sel = SelectionContext(command: "npm run dev", text: "Error: listen EADDRINUSE :::3000")
    let r = ChatPrompt.build(folder: nil, branch: nil, recent: [], attached: [], selection: sel, history: [],
                             question: "why?", budget: 100_000)
    let text = r.messages.last!.text
    #expect(text.contains("EADDRINUSE :::3000") && text.contains("$ npm run dev"))
    #expect(!text.contains("No terminal output is shared") && !text.contains("Recent blocks"))
}
@Test func severalAttachedBlocksAreAllSent() {
    let r = ChatPrompt.build(folder: nil, branch: nil, recent: [], attached: [block(1, lines: 3), block(2, lines: 3)],
                             history: [], question: "compare", budget: 100_000)
    let text = r.messages.last!.text
    #expect(text.contains("$ c-01") && text.contains("$ c-02") && text.contains("The blocks the question is about"))
}
@Test func longSelectionKeepsItsEndWithinBudget() {
    let sel = SelectionContext(command: "x", text: (1...3_000).map { "line\($0)" }.joined(separator: "\n"))
    let r = ChatPrompt.build(folder: nil, branch: nil, recent: [], attached: [], selection: sel, history: [],
                             question: "q", budget: 5_000)
    #expect(total(r) <= 5_000)
    #expect(r.messages.last!.text.contains("line3000") && !r.messages.last!.text.contains("line1\n"))
}
@Test func logQuestionsAreRecognised() {
    for q in ["kenapa error ini?", "Why did the build fail?", "apa maksud log di atas?", "jelasin output barusan",
              "server saya nyangkut", "what does this mean?", "EADDRINUSE gimana fix?", "kok gagal ya",
              "Explain this block.", "apa yang salah dengan ini", "what went wrong in the last command"] {
        #expect(LogIntent.needsOutput(q), "\(q)")
    }
}
@Test func generalQuestionsDontNeedOutput() {
    for q in ["how do I undo the last git commit?", "apa beda let dan var di swift?", "cara install node 20 pakai nvm",
              "write a regex for emails", "jelaskan apa itu docker", "apa itu kubernetes?", "rekomendasi font untuk coding"] {
        #expect(!LogIntent.needsOutput(q), "\(q)")
    }
}
@Test func commitPromptTrimsDiffAndListsUntracked() {
    let diff = String(repeating: "+line\n", count: 20_000)
    let r = CommitPrompt.build(diff: diff, untracked: ["a.txt", "b.txt"], recentSubjects: ["feat: x", "fix: y"])
    let text = r.messages.last!.text
    #expect(text.count <= 41_000)
    #expect(text.contains("Untracked: a.txt, b.txt") && text.contains("- feat: x"))
    #expect(!r.system.isEmpty)
}
@Test func flattenedTranscriptOrder() {
    let r = AIRequest(system: "s", messages: [AIMessage(role: .user, text: "a"), AIMessage(role: .assistant, text: "b"),
                                              AIMessage(role: .user, text: "c")])
    let f = r.flattened()
    let ia = f.range(of: "User:\na")!.lowerBound, ib = f.range(of: "Assistant:\nb")!.lowerBound, ic = f.range(of: "User:\nc")!.lowerBound
    #expect(ia < ib && ib < ic)
    #expect(AIRequest(system: "s", messages: [AIMessage(role: .user, text: "only")]).flattened() == "only")
}
@Test func commitMessageIsCleanedOfFencesAndSpace() {
    #expect(CommitPrompt.clean("\n```\nfeat: add x\n\nbody\n```\n") == "feat: add x\n\nbody")
    #expect(CommitPrompt.clean("```text\nfix: y\n```") == "fix: y")
    #expect(CommitPrompt.clean("  chore: z  ") == "chore: z")
}
