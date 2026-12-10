import Foundation
import Testing
@testable import AEOTCore

@Test func appendSelectsNewTab() { var l = TabList<Int>(); l.append(1); l.append(2); #expect(l.ids == [1, 2] && l.selected == 2) }
@Test func removeSelectedPicksRightThenLeft() {
    var l = TabList<Int>(); [1, 2, 3].forEach { l.append($0) }; l.select(2)
    l.remove(2); #expect(l.selected == 3)
    l.remove(3); #expect(l.selected == 1)
    l.remove(1); #expect(l.selected == nil && l.ids.isEmpty)
}
@Test func removeUnselectedKeepsSelection() { var l = TabList<Int>(); [1, 2, 3].forEach { l.append($0) }; l.remove(1); #expect(l.selected == 3) }
@Test func selectIndexIgnoresOutOfRange() { var l = TabList<Int>(); [1, 2].forEach { l.append($0) }; l.select(index: 0); #expect(l.selected == 1); l.select(index: 5); #expect(l.selected == 1) }
@Test func nextPreviousWrap() { var l = TabList<Int>(); [1, 2, 3].forEach { l.append($0) }; l.selectNext(); #expect(l.selected == 1); l.selectPrevious(); #expect(l.selected == 3) }

@Test func moveReordersAndKeepsSelection() {
    var l = TabList<Int>(); [1, 2, 3, 4].forEach { l.append($0) }; l.select(2)
    l.move(fromOffsets: IndexSet(integer: 0), toOffset: 3)   // drag 1 below 3
    #expect(l.ids == [2, 3, 1, 4] && l.selected == 2)
    l.move(fromOffsets: IndexSet(integer: 3), toOffset: 0)   // drag 4 to the top
    #expect(l.ids == [4, 2, 3, 1])
    l.select(index: 0); #expect(l.selected == 4)
}

@Test func moveIgnoresOutOfRangeOffsets() {
    var l = TabList<Int>(); [1, 2].forEach { l.append($0) }
    l.move(fromOffsets: IndexSet(integer: 5), toOffset: 0)
    l.move(fromOffsets: IndexSet(integer: 0), toOffset: 9)
    #expect(l.ids == [2, 1])
}
