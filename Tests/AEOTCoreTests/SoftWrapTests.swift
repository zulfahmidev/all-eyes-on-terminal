import Foundation
import Testing
@testable import AEOTCore

@Test func joinGluesContinuationsOnly() {
    #expect(SoftWrap.join(["{\"a\":", "1}", "next"], continues: [false, true, false]) == "{\"a\":1}\nnext")
}
@Test func joinIgnoresAContinuationOfAHiddenLine() {
    // The first shown line may continue a line that was dropped: nothing to glue it to.
    #expect(SoftWrap.join(["tail", "x"], continues: [true, false]) == "tail\nx")
}
@Test func joinToleratesMissingFlags() {
    #expect(SoftWrap.join(["a", "b"], continues: []) == "a\nb")
}
@Test func softBreaksAreTheNewlinesBeforeContinuations() {
    // "ab\ncd\ne": the newline at 2 is soft (line 1 continues line 0), the one at 5 is real.
    #expect(SoftWrap.softBreaks(lineLengths: [2, 2, 1], continues: [false, true, false]) == IndexSet([2]))
    #expect(SoftWrap.softBreaks(lineLengths: [2, 2], continues: [true, true]) == IndexSet([2]))
}
@Test func copiedRangeDropsSoftBreaks() {
    let s = "{\"a\":\n1}\nnext" as NSString
    let soft = SoftWrap.softBreaks(lineLengths: [5, 2, 4], continues: [false, true, false])
    #expect(SoftWrap.text(s, ranges: [NSRange(location: 0, length: s.length)], softBreaks: soft) == "{\"a\":1}\nnext")
    // A selection starting in the middle of the first row.
    #expect(SoftWrap.text(s, ranges: [NSRange(location: 2, length: 6)], softBreaks: soft) == "a\":1}")
}
@Test func severalRangesAreJoinedByNewlines() {
    let s = "ab\ncd" as NSString
    let soft = SoftWrap.softBreaks(lineLengths: [2, 2], continues: [false, true])
    #expect(SoftWrap.text(s, ranges: [NSRange(location: 0, length: 1), NSRange(location: 4, length: 1)], softBreaks: soft) == "a\nd")
}
@Test func outOfBoundsRangesAreSkipped() {
    let s = "ab" as NSString
    #expect(SoftWrap.text(s, ranges: [NSRange(location: 1, length: 5), NSRange(location: 0, length: 1)], softBreaks: []) == "a")
}
@Test func filteredContinuationsNeedTheirPreviousLineShown() {
    // Lines 0-1-2 are one long line, 3 and 4 another; the filter shows 1, 2 and 4.
    let continues = [false, true, true, false, true]
    #expect(SoftWrap.filtered(continues, indices: [1, 2, 4]) == [false, true, false])
}
@Test func aBreakThatIsNotANewlineIsKept() {
    // Breaks out of step with the text never drop a real character.
    #expect(SoftWrap.text("abc" as NSString, ranges: [NSRange(location: 0, length: 3)], softBreaks: [1]) == "abc")
}
