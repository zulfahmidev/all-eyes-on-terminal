import Foundation

/// How to turn the lines a text view shows into new lines with the least work: drop some
/// lines at the top (a block at its line cap loses its oldest lines as new ones arrive),
/// keep the next ones that are unchanged, replace the rest.
public struct LineUpdatePlan: Equatable {
    /// Lines removed from the top.
    public var dropped: Int
    /// Lines after those that stay as they are.
    public var kept: Int

    /// The plan for `old` → `new`. `maxShift` bounds the search for dropped lines.
    public static func make<T: Equatable>(old: [T], new: [T], maxShift: Int = 400) -> LineUpdatePlan {
        var dropped = 0
        // Any shift where the old line equals the new first line gives the right result:
        // the kept lines are checked one by one below.
        if let first = new.first, let oldFirst = old.first, oldFirst != first,
           let d = old.prefix(maxShift).dropFirst().firstIndex(of: first) {
            dropped = d
        }
        var kept = 0
        let common = min(old.count - dropped, new.count)
        while kept < common, old[dropped + kept] == new[kept] { kept += 1 }
        return LineUpdatePlan(dropped: dropped, kept: kept)
    }

    /// `old` with the plan applied, given the replacement lines (for tests and checks).
    public func apply<T>(to old: [T], new: [T]) -> [T] {
        Array(old[dropped..<(dropped + kept)]) + new[kept...]
    }
}
