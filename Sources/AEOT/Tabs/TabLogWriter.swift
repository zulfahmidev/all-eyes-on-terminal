import Foundation
import AEOTCore

/// Where tabs' output is saved, and the queue that encodes and writes it.
@MainActor
enum AppTabLogs {
    static let store = TabLogStore(root: AppEnvironments.supportDirectory.appendingPathComponent("tablogs", isDirectory: true))
    static let queue = DispatchQueue(label: "aeot.tablogs", qos: .utility)
}

/// Saves one tab's blocks to `tablogs/<logID>/`: finished blocks once, a running block at
/// most every 10 s, everything at once on `flush`. Encoding and writing run on
/// `AppTabLogs.queue`; only `flush` waits for them.
@MainActor
final class TabLogWriter {
    private(set) var logID: UUID
    private var planner = TabLogPlanner()
    private var latest: (blocks: [BlockSnapshot], keys: [Int: String])?
    private var deleted = false
    /// The log being restored from (it may no longer be `logID` after `startNew`).
    private var restoringLog: UUID?

    init(logID: UUID) {
        self.logID = logID
    }

    /// The saved blocks are being loaded: write nothing until `finishRestore`, or the first
    /// index written would drop their files.
    func beginRestore() {
        restoringLog = logID
        planner.beginRestore()
    }

    /// The saved blocks are loaded and shown (already on disk). With `discardSaved` (the tab
    /// was cleared meanwhile) they are deleted instead and saving starts afresh.
    func finishRestore(_ restored: [BlockSnapshot], keys: [Int: String], discardSaved: Bool) {
        let source = restoringLog ?? logID
        restoringLog = nil
        if source != logID {
            // Moved to a new log meanwhile (Save As): the restored blocks stay with the old
            // one, which now belongs to the old workspace and is never deleted from here.
            planner.exclude(restored.compactMap { keys[$0.id] })
        } else if discardSaved {
            planner = TabLogPlanner()
            let (store, id) = (AppTabLogs.store, logID)
            AppTabLogs.queue.async { store.delete(logID: id) }
        } else {
            planner.assumeWritten(Self.entries(Self.savable(restored, keys: keys), keys: keys, stopped: nil))
        }
    }

    /// The tab's blocks changed (or time passed, via `tick`).
    func update(_ blocks: [BlockSnapshot], keys: [Int: String]) {
        latest = (blocks, keys)
        run(blocks, keys: keys, flush: false, stopped: nil)
    }

    /// Re-plans the last blocks seen (a running block may be due).
    func tick() {
        guard let latest else { return }
        run(latest.blocks, keys: latest.keys, flush: false, stopped: nil)
    }

    /// Writes everything that changed and waits for it. A running block is saved as stopped.
    func flush(_ blocks: [BlockSnapshot], keys: [Int: String], stopped: StopReason?) {
        run(blocks, keys: keys, flush: true, stopped: stopped)
        AppTabLogs.queue.sync {}
    }

    /// The tab closed: its saved output goes, and nothing more is written.
    func deleteAll() {
        deleted = true
        latest = nil
        let (store, id) = (AppTabLogs.store, logID)
        AppTabLogs.queue.async { store.delete(logID: id) }
    }

    /// Writes from now on go to a new, empty log; the blocks with these keys stay with the
    /// old one and are never written to the new one.
    func startNew(_ newID: UUID, leaving keys: [String]) {
        logID = newID
        planner = TabLogPlanner()
        planner.exclude(keys)
    }

    private func run(_ blocks: [BlockSnapshot], keys: [Int: String], flush: Bool, stopped: StopReason?) {
        guard !deleted else { return }
        let saved = Self.savable(blocks, keys: keys)
        let plan = planner.plan(Self.entries(saved, keys: keys, stopped: stopped), now: ProcessInfo.processInfo.systemUptime,
                                flush: flush)
        guard !plan.write.isEmpty || plan.index != nil else { return }
        let toWrite = Set(plan.write)
        let files: [SavedBlock] = saved.compactMap { b in
            guard let key = keys[b.id], toWrite.contains(key) else { return nil }
            return Self.savedBlock(b, key: key, stopped: stopped)
        }
        let index = plan.index.map { TabLogIndex(savedAt: Date(), keys: $0) }
        let (store, id) = (AppTabLogs.store, logID)
        AppTabLogs.queue.async {
            for file in files { try? store.writeBlock(file, logID: id) }
            if let index { try? store.replaceIndex(index, logID: id) }
        }
    }

    /// Blocks worth saving (an empty startup block isn't), with a key.
    private static func savable(_ blocks: [BlockSnapshot], keys: [Int: String]) -> [BlockSnapshot] {
        blocks.filter { ($0.command != nil || !$0.lines.isEmpty) && keys[$0.id] != nil }
    }

    /// One entry per block; the version covers everything saved (lines, status, stop).
    private static func entries(_ blocks: [BlockSnapshot], keys: [Int: String], stopped: StopReason?) -> [TabLogEntry] {
        blocks.compactMap { b in
            guard let key = keys[b.id] else { return nil }
            var h = Hasher()
            h.combine(b.version)
            h.combine(b.isRunning)
            h.combine(b.exitCode)
            h.combine(b.duration)
            h.combine(b.command)
            h.combine(b.hiddenLineCount)
            h.combine(b.stopped ?? (b.isRunning ? stopped : nil))
            return TabLogEntry(key: key, version: h.finalize(), isRunning: b.isRunning)
        }
    }

    private static func savedBlock(_ b: BlockSnapshot, key: String, stopped: StopReason?) -> SavedBlock {
        SavedBlock(key: key, command: b.command, directory: b.directory, duration: b.duration, exitCode: b.exitCode,
                   isFailed: b.isFailed, stopped: b.stopped ?? (b.isRunning ? stopped : nil),
                   hiddenLineCount: b.hiddenLineCount, lines: b.lines, continues: b.continues)
    }
}
