import Foundation
import AEOTCore

/// What the UI needs to draw one block.
struct BlockSnapshot: Identifiable, Equatable {
    let id: Int
    var command: String?
    var directory: String?
    var duration: TimeInterval?
    var isRunning: Bool
    var isFailed: Bool
    var isAwaitingInput = false
    var exitCode: Int32? = nil
    var lines: [StyledLine]
    /// Per line: it continues the line before it (a long line wrapped at the terminal
    /// width). Copied text joins those lines (`SoftWrap`). Changes together with `lines`.
    var continues: [Bool] = []
    /// Older lines not rendered (only the last `TerminalSession.maxRenderedLines` are).
    var hiddenLineCount: Int
    /// Bumped whenever `lines` change, so views can skip re-rendering.
    var version: Int
    /// A restored block that was still running when its tab was saved.
    var stopped: StopReason? = nil

    /// `lines` always change together with `version`, so comparing versions stands in for
    /// comparing up to 1000 lines (done several times per output flush).
    static func == (a: BlockSnapshot, b: BlockSnapshot) -> Bool {
        a.id == b.id && a.version == b.version && a.hiddenLineCount == b.hiddenLineCount
            && a.isRunning == b.isRunning && a.isFailed == b.isFailed && a.isAwaitingInput == b.isAwaitingInput
            && a.exitCode == b.exitCode && a.duration == b.duration && a.command == b.command && a.directory == b.directory
            && a.lines.count == b.lines.count && a.stopped == b.stopped
    }
}
