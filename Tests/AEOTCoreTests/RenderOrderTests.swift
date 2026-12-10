import Testing
@testable import AEOTCore

@Test func olderRenderDoesNotReplaceNewerOne() {
    // An async render finishing after a synchronous one (e.g. at quit) must not undo it.
    var order = RenderOrder()
    let async = order.next()
    let sync = order.next()
    let newer = order.accept(block: 1, from: sync)
    let older = order.accept(block: 1, from: async)
    // A block only the older render styled is still the newest for that block.
    let onlyOlder = order.accept(block: 2, from: async)
    #expect(newer && !older && onlyOlder)
}

@Test func renderOrderForgetsGoneBlocks() {
    var order = RenderOrder()
    let a = order.next()
    _ = order.accept(block: 1, from: a)
    _ = order.accept(block: 2, from: a)
    order.keep([2])
    #expect(order.count == 1)
}
