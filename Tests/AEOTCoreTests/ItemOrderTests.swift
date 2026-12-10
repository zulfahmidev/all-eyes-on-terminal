import Testing
@testable import AEOTCore

private let all = ["general", "environment", "sourceControl", "graph", "aliases", "ai"]

@Test func storedOrderIsUsedAndNewItemsAppended() {
    #expect(ItemOrder.resolve(stored: "ai,general", all: all) == ["ai", "general", "environment", "sourceControl", "graph", "aliases"])
}
@Test func unknownAndDuplicateStoredItemsAreIgnored() {
    #expect(ItemOrder.resolve(stored: "old,ai,ai,,general", all: all).prefix(2) == ["ai", "general"])
    #expect(ItemOrder.resolve(stored: "", all: all) == all)
}
@Test func movingAnItemOntoAnotherTakesItsPlace() {
    // Dragged to the right: lands after the target; to the left: before it.
    #expect(ItemOrder.move("general", onto: "graph", in: all) == ["environment", "sourceControl", "graph", "general", "aliases", "ai"])
    #expect(ItemOrder.move("ai", onto: "environment", in: all) == ["general", "ai", "environment", "sourceControl", "graph", "aliases"])
    #expect(ItemOrder.move("ai", onto: "ai", in: all) == all)
    #expect(ItemOrder.move("nope", onto: "ai", in: all) == all)
}
@Test func orderRoundTripsThroughStorage() {
    let order = ItemOrder.move("ai", onto: "general", in: all)
    #expect(ItemOrder.resolve(stored: ItemOrder.storage(order), all: all) == order)
}

@Test func promotedItemTakesTheLastShownSlot() {
    let order = ["general", "ai", "environment", "sourceControl", "graph", "aliases", "notes"]
    let r = ItemOrder.promote("notes", visible: 4, in: order)
    #expect(r == ["general", "ai", "environment", "notes", "sourceControl", "graph", "aliases"])
    // Already shown: unchanged.
    #expect(ItemOrder.promote("ai", visible: 4, in: order) == order)
    #expect(ItemOrder.promote("missing", visible: 4, in: order) == order)
}
