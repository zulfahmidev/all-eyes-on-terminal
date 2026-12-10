import Testing
@testable import AEOTCore

private func check(_ old: [String], _ new: [String], dropped: Int? = nil, kept: Int? = nil) {
    let plan = LineUpdatePlan.make(old: old, new: new)
    #expect(plan.apply(to: old, new: new) == new)
    if let dropped { #expect(plan.dropped == dropped) }
    if let kept { #expect(plan.kept == kept) }
}

@Test func appendedLinesKeepTheOldOnes() {
    check(["a", "b"], ["a", "b", "c"], dropped: 0, kept: 2)
    check(["a", "b"], ["a", "bb", "c"], dropped: 0, kept: 1)   // the last line grew
}
@Test func cappedBlockDropsTopLinesInsteadOfRebuilding() {
    let old = (1...1000).map { "line \($0)" }
    let new = (6...1005).map { "line \($0)" }
    check(old, new, dropped: 5, kept: 995)
}
@Test func repeatedLinesStillGiveTheRightText() {
    check(["x", "x", "x", "y"], ["x", "x", "y", "z"])
    check(["a", "x", "a", "x"], ["x", "a", "x", "a", "x"])
    check(Array(repeating: "same", count: 50) + ["end"], Array(repeating: "same", count: 49) + ["end", "new"])
}
@Test func unrelatedOrEmptyTextIsReplaced() {
    check(["a", "b"], ["c", "d"], dropped: 0, kept: 0)
    check([], ["a"], dropped: 0, kept: 0)
    check(["a"], [], dropped: 0, kept: 0)
    check(["a", "b", "c"], ["a"], dropped: 0, kept: 1)
}
@Test func shiftsBeyondTheLimitRebuild() {
    let old = (1...1000).map { "l\($0)" }
    let new = (600...1600).map { "l\($0)" }
    let plan = LineUpdatePlan.make(old: old, new: new, maxShift: 400)
    #expect(plan.dropped == 0 && plan.kept == 0)
    #expect(plan.apply(to: old, new: new) == new)
}
