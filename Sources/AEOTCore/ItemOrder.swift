import Foundation

/// A user-chosen order of fixed items (e.g. the panel's page icons), stored as text.
public enum ItemOrder {
    /// The stored order, without unknown or repeated items, plus any items it lacks (in
    /// their default order) at the end.
    public static func resolve(stored: String, all: [String]) -> [String] {
        var seen = Set<String>()
        let known = Set(all)
        let fromStorage = stored.split(separator: ",").map(String.init).filter { known.contains($0) && seen.insert($0).inserted }
        return fromStorage + all.filter { !seen.contains($0) }
    }

    public static func storage(_ order: [String]) -> String {
        order.joined(separator: ",")
    }

    /// `item` dropped onto `target`: it takes the target's place (after it when moving
    /// right, before it when moving left).
    public static func move(_ item: String, onto target: String, in order: [String]) -> [String] {
        guard item != target, let from = order.firstIndex(of: item), let to = order.firstIndex(of: target) else { return order }
        var result = order
        result.remove(at: from)
        result.insert(item, at: to)
        return result
    }

    /// With only the first `visible` items shown (the rest in a "more" menu): `item` picked
    /// from the menu takes the last shown slot, and the item there moves to the menu's top.
    /// Shown items stay where they are.
    public static func promote(_ item: String, visible: Int, in order: [String]) -> [String] {
        guard visible > 0, let from = order.firstIndex(of: item), from >= visible else { return order }
        var result = order
        result.remove(at: from)
        result.insert(item, at: visible - 1)
        return result
    }
}
