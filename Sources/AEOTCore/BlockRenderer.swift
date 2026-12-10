import Foundation

/// The block emulators of one tab. Feeding and styling run off the main thread, so a
/// noisy command (`yes`, `cat bigfile`) doesn't stall the UI.
///
/// Not thread-safe by itself: use one instance from one serial queue.
public final class BlockRenderer: @unchecked Sendable {
    public struct Rendered: Equatable {
        public var lines: [StyledLine]
        /// Per line: it continues the line before it (see `SoftWrap`).
        public var continues: [Bool] = []
        public var total: Int
    }

    private var screens: [Int: BlockScreen] = [:]
    /// Blocks whose emulator was dropped after their final render.
    private var frozen: Set<Int> = []
    private let scrollback: Int

    public init(scrollback: Int) {
        self.scrollback = scrollback
    }

    public func feed(_ id: Int, _ bytes: [UInt8], cols: Int) {
        // A frozen block is finished and gets no output; never restart it empty.
        guard !frozen.contains(id) else { return }
        let screen = screens[id] ?? {
            let s = BlockScreen(cols: cols, scrollback: scrollback)
            screens[id] = s
            return s
        }()
        screen.feed(bytes)
    }

    public func resize(_ ids: [Int], cols: Int) {
        for id in ids { screens[id]?.resize(cols: cols) }
    }

    /// Styles the given blocks; blocks without an emulator (no output, or frozen) are left out.
    public func render(_ ids: Set<Int>, limit: Int) -> [Int: Rendered] {
        var result: [Int: Rendered] = [:]
        for id in ids {
            guard let screen = screens[id] else { continue }
            let r = screen.lines(limit: limit)
            result[id] = Rendered(lines: r.lines, continues: r.continues, total: r.total)
        }
        return result
    }

    /// Drops emulators of blocks that are gone (`live` doesn't contain them) and of
    /// finished blocks (`finished`) whose output is final — their rendered lines are kept
    /// by the caller, so their memory (a full terminal each) can go.
    public func retain(live: Set<Int>, finished: Set<Int>) {
        screens = screens.filter { live.contains($0.key) && !finished.contains($0.key) }
        frozen.formUnion(finished)
        frozen.formIntersection(live)
    }

    public var emulatorCount: Int { screens.count }
}
