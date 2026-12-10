import Testing
@testable import AEOTCore

@Test func enterAtPromptSubmitsAndRecords() { #expect(InputKeyDecision.decide(.enter, boxText: "ls", atPrompt: true) == .submit(bytes: SubmitEncoder.encode("ls", atPrompt: true), recordHistory: true)) }
@Test func emptyEnterSendsCarriageReturnWithoutHistory() { #expect(InputKeyDecision.decide(.enter, boxText: "", atPrompt: true) == .submit(bytes: [13], recordHistory: false)) }
@Test func enterWhileRunningDoesNotRecord() { #expect(InputKeyDecision.decide(.enter, boxText: "y", atPrompt: false) == .submit(bytes: Array("y\r".utf8), recordHistory: false)) }
@Test func shiftEnterInsertsNewline() { #expect(InputKeyDecision.decide(.shiftEnter, boxText: "x", atPrompt: true) == .insertNewline) }
@Test func ctrlCClearsBoxAtPrompt() { #expect(InputKeyDecision.decide(.controlC, boxText: "abc", atPrompt: true) == .clearBox) }
@Test func ctrlCOnEmptyBoxSendsInterrupt() { #expect(InputKeyDecision.decide(.controlC, boxText: "", atPrompt: true) == .sendToPTY([3])) }
@Test func ctrlCWhileRunningAlwaysInterrupts() { #expect(InputKeyDecision.decide(.controlC, boxText: "abc", atPrompt: false) == .sendToPTY([3])) }
@Test func ctrlDOnEmptySendsEOF() { #expect(InputKeyDecision.decide(.controlD, boxText: "", atPrompt: true) == .sendToPTY([4])) }
@Test func ctrlDWithTextPassesThrough() { #expect(InputKeyDecision.decide(.controlD, boxText: "abc", atPrompt: true) == .passThrough) }
@Test func ctrlLClears() { #expect(InputKeyDecision.decide(.controlL, boxText: "", atPrompt: true) == .sendToPTY([12])) }
@Test func upDownHistoryOnlyAtEdges() {
    #expect(InputKeyDecision.decide(.up(atFirstLine: true), boxText: "", atPrompt: true) == .historyPrevious)
    #expect(InputKeyDecision.decide(.up(atFirstLine: false), boxText: "a\nb", atPrompt: true) == .passThrough)
    #expect(InputKeyDecision.decide(.down(atLastLine: true), boxText: "", atPrompt: true) == .historyNext)
    #expect(InputKeyDecision.decide(.down(atLastLine: false), boxText: "a\nb", atPrompt: true) == .passThrough)
}
@Test func tabIsIgnored() { #expect(InputKeyDecision.decide(.tab, boxText: "gi", atPrompt: true) == .ignore) }
