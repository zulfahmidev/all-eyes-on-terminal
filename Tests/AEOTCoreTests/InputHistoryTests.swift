import Testing
@testable import AEOTCore

@Test func walksBackAndForwardRestoringDraft() {
    var h = InputHistory(); h.record("ls"); h.record("pwd")
    #expect(h.previous(current: "gi") == "pwd")
    #expect(h.previous(current: "pwd") == "ls")
    #expect(h.previous(current: "ls") == nil)
    #expect(h.next() == "pwd")
    #expect(h.next() == "gi")
    #expect(h.next() == nil)
}
@Test func ignoresBlankAndConsecutiveDuplicates() {
    var h = InputHistory(); h.record("ls"); h.record("ls"); h.record("   "); h.record("")
    #expect(h.previous(current: "") == "ls")
    #expect(h.previous(current: "ls") == nil)
}
@Test func recordResetsNavigation() {
    var h = InputHistory(); h.record("a"); _ = h.previous(current: ""); h.record("b")
    #expect(h.previous(current: "") == "b")
}
