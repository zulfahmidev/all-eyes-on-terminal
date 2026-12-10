import Foundation

/// Ordered tabs plus the selected one. Holds only IDs; sessions live elsewhere.
public struct TabList<ID: Hashable> {
    public private(set) var ids: [ID] = []
    public private(set) var selected: ID?

    public init() {}

    /// Adds a tab at the end and selects it.
    public mutating func append(_ id: ID) {
        ids.append(id)
        selected = id
    }

    /// Removes a tab. If it was selected, selects the tab to its right, else to its left.
    public mutating func remove(_ id: ID) {
        guard let index = ids.firstIndex(of: id) else { return }
        ids.remove(at: index)
        guard selected == id else { return }
        if ids.isEmpty {
            selected = nil
        } else {
            selected = ids[min(index, ids.count - 1)]
        }
    }

    public mutating func select(_ id: ID) {
        if ids.contains(id) { selected = id }
    }

    /// Selects by 0-based position; out-of-range positions are ignored.
    public mutating func select(index: Int) {
        if ids.indices.contains(index) { selected = ids[index] }
    }

    /// Reorders tabs (List drag-and-drop semantics); the selection stays on the same tab.
    public mutating func move(fromOffsets source: IndexSet, toOffset destination: Int) {
        let source = source.filteredIndexSet { ids.indices.contains($0) }
        guard !source.isEmpty else { return }
        let destination = min(max(destination, 0), ids.count)
        let moving = source.sorted().map { ids[$0] }
        var rest = ids.enumerated().filter { !source.contains($0.offset) }.map(\.element)
        let insertAt = destination - source.filter { $0 < destination }.count
        rest.insert(contentsOf: moving, at: max(0, min(insertAt, rest.count)))
        ids = rest
    }

    /// Puts the tabs in a new order; ignored unless it holds exactly the same tabs.
    public mutating func reorder(_ newOrder: [ID]) {
        guard newOrder.count == ids.count, Set(newOrder) == Set(ids) else { return }
        ids = newOrder
    }

    public mutating func selectNext() { step(by: 1) }
    public mutating func selectPrevious() { step(by: -1) }

    /// Next/previous tab, passing over the ones `hidden` says are out of sight (tabs of a
    /// collapsed group); if every other tab is hidden, a plain step.
    public mutating func selectNext(skipping hidden: (ID) -> Bool) { step(by: 1, skipping: hidden) }
    public mutating func selectPrevious(skipping hidden: (ID) -> Bool) { step(by: -1, skipping: hidden) }

    private mutating func step(by delta: Int, skipping hidden: (ID) -> Bool = { _ in false }) {
        guard !ids.isEmpty else { return }
        let current = selected.flatMap { ids.firstIndex(of: $0) } ?? 0
        for n in 1..<max(ids.count, 2) {
            let candidate = ids[((current + delta * n) % ids.count + ids.count) % ids.count]
            if !hidden(candidate) {
                selected = candidate
                return
            }
        }
        selected = ids[(current + delta + ids.count) % ids.count]
    }
}
