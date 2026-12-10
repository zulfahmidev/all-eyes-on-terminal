import Foundation

/// One command and its output, or the startup output before the first prompt.
public struct Block: Identifiable, Equatable {
    public let id: Int
    /// nil for the startup block (output printed before the first prompt).
    public var command: String?
    public var directory: String?
    public var startedAt: TimeInterval?
    public var duration: TimeInterval?
    public var exitCode: Int32?
    public var isRunning: Bool
    /// A submitted line that hasn't run (yet): the shell wants more input (e.g. an
    /// unclosed quote) or is about to report a parse error.
    public var isAwaitingInput = false
    /// The submitted line never ran as a command (parse error / cancelled continuation).
    public var neverRan = false

    public var isFailed: Bool { exitCode.map { $0 != 0 } ?? false }
}

/// Turns shell events into blocks. Output bytes themselves are rendered elsewhere
/// (per block); the store only says which block they belong to.
public struct BlockStore {
    public static let maxBlocks = 500

    public private(set) var blocks: [Block] = []
    /// The shell's working directory as last reported.
    public private(set) var directory: String?

    private enum Phase { case startup, prompt, submitted(command: String, block: Int?), command(Int), finished }
    private var phase = Phase.startup
    private var nextID = 1

    public init() {}

    /// True between a command's start and end markers. Text submitted then is input for
    /// that command (e.g. an answer to `read`), not a new command.
    /// True once any command has started; unlike `blocks`, `clear()` does not reset it.
    public private(set) var hasStartedCommand = false

    public var isCommandRunning: Bool {
        if case .command = phase { return true }
        return false
    }

    /// Applies one event. Returns the ids of blocks whose content changed.
    @discardableResult
    public mutating func apply(_ event: ShellEvent, now: TimeInterval) -> Set<Int> {
        switch event {
        case .output(let bytes):
            switch phase {
            case .startup:
                if blocks.last?.command != nil || blocks.isEmpty {
                    append(Block(id: takeID(), command: nil, directory: directory, isRunning: false))
                }
                return [blocks[blocks.count - 1].id]
            case .command(let id):
                _ = bytes
                return index(of: id) == nil ? [] : [id]
            case .submitted(let command, let blockID):
                if let blockID { return index(of: blockID) == nil ? [] : [blockID] }
                // The newline after the accepted line alone isn't worth a block.
                guard bytes.contains(where: { $0 != 0x0d && $0 != 0x0a && $0 != 0x20 }) else { return [] }
                var block = Block(id: takeID(), command: command, directory: directory, startedAt: now, isRunning: true)
                block.isAwaitingInput = true
                block.neverRan = true
                append(block)
                phase = .submitted(command: command, block: block.id)
                return [block.id]
            case .prompt, .finished:
                return []
            }
        case .promptStart:
            // A provisional block the shell never resolved stops waiting.
            var changed: Set<Int> = []
            if case .submitted(_, let blockID?) = phase, let i = index(of: blockID) {
                blocks[i].isAwaitingInput = false
                blocks[i].isRunning = false
                changed.insert(blockID)
            }
            phase = .prompt
            return changed
        case .commandStart(let command):
            // A second start while one is running (e.g. a nested shell) is not a new block.
            if case .command = phase { return [] }
            // The line finally ran: its provisional block makes way for the real one.
            if case .submitted(_, let provisional?) = phase { blocks.removeAll { $0.id == provisional } }
            hasStartedCommand = true
            let block = Block(id: takeID(), command: command, directory: directory, startedAt: now, isRunning: true)
            append(block)
            phase = .command(block.id)
            return [block.id]
        case .commandEnd(let exitCode):
            guard case .command(let id) = phase else { return [] }
            phase = .finished
            guard let i = index(of: id) else { return [] }
            blocks[i].exitCode = exitCode
            blocks[i].duration = blocks[i].startedAt.map { now - $0 }
            blocks[i].isRunning = false
            return [id]
        case .currentDirectory(let dir):
            directory = dir
            return []
        case .toolPath:
            return []
        case .lineSubmitted(let line):
            switch phase {
            case .submitted(let command, let blockID):
                // A continuation line (after an unclosed quote etc.).
                let joined = command + "\n" + line
                if let blockID, let i = index(of: blockID) { blocks[i].command = joined }
                phase = .submitted(command: joined, block: blockID)
                return blockID.map { [$0] } ?? []
            case .command:
                return []
            default:
                if line.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return [] }
                phase = .submitted(command: line, block: nil)
                return []
            }
        case .lineAborted(let exitCode):
            guard case .submitted(_, let blockID) = phase else { return [] }
            phase = .finished
            guard let blockID, let i = index(of: blockID) else { return [] }
            blocks[i].isAwaitingInput = false
            blocks[i].isRunning = false
            blocks[i].exitCode = exitCode
            blocks[i].duration = blocks[i].startedAt.map { now - $0 }
            return [blockID]
        }
    }

    /// Removes every block except one that is still running.
    public mutating func clear() {
        blocks.removeAll { !$0.isRunning }
    }

    private mutating func takeID() -> Int {
        defer { nextID += 1 }
        return nextID
    }

    private mutating func append(_ block: Block) {
        blocks.append(block)
        if blocks.count > Self.maxBlocks { blocks.removeFirst(blocks.count - Self.maxBlocks) }
    }

    private func index(of id: Int) -> Int? {
        blocks.lastIndex { $0.id == id }
    }
}
