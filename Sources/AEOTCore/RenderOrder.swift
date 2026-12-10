/// Numbers block renders so an older render that is applied late (it was queued before a
/// synchronous one) never replaces a block's newer lines.
public struct RenderOrder: Sendable {
    private var last = 0
    private var applied: [Int: Int] = [:]

    public init() {}

    /// The number of a new render.
    public mutating func next() -> Int {
        last += 1
        return last
    }

    /// Whether `render`'s lines for `block` are the newest so far (then they count as applied).
    public mutating func accept(block: Int, from render: Int) -> Bool {
        guard (applied[block] ?? 0) <= render else { return false }
        applied[block] = render
        return true
    }

    /// Forgets blocks that are gone.
    public mutating func keep(_ blocks: Set<Int>) {
        applied = applied.filter { blocks.contains($0.key) }
    }

    public var count: Int { applied.count }
}
