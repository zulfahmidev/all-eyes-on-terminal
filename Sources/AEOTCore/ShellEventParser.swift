import Foundation

/// Something the shell reported through the PTY stream.
public enum ShellEvent: Equatable {
    /// Bytes to display, in order.
    case output([UInt8])
    /// The shell is about to draw its prompt.
    case promptStart
    /// A command started (with its command line); what follows is its output.
    case commandStart(command: String?)
    /// The command finished.
    case commandEnd(exitCode: Int32?)
    /// The shell's working directory.
    case currentDirectory(String)
    /// Where a tool (e.g. "node") resolves in the shell's PATH; nil when it isn't found.
    case toolPath(tool: String, path: String?)
    /// The line editor accepted a line (it may still fail to parse or need more lines).
    case lineSubmitted(command: String)
    /// A submitted line never ran as a command (parse error, cancelled continuation).
    case lineAborted(exitCode: Int32?)
}

/// Splits PTY output into display bytes and AEOT's shell-integration events.
///
/// AEOT uses its own private OSC (`ESC ] 6973 ; … BEL`) so markers from other tools
/// (iTerm2's or powerlevel10k's OSC 133, a remote shell's OSC 7) are left alone:
/// `A` prompt start, `C[;<percent-encoded command>]` command start,
/// `D[;<exit code>]` command end, `P;<percent-encoded path>` working directory,
/// `T;<tool>;<percent-encoded path>` where a tool such as node resolves.
/// Escape sequences cut across chunk boundaries are held until the rest arrives.
///
/// With a `nonce`, markers must read `ESC ] 6973 ; <nonce> ; …`: the nonce lives only in
/// the shell (not exported), so a program's output (`cat`, ssh, curl …) can't forge
/// markers; markers with a wrong or missing nonce are dropped.
/// OSC 52 clipboard *queries* are dropped too, so output can't read the clipboard.
public struct ShellEventParser {
    private static let esc: UInt8 = 0x1b
    private static let bel: UInt8 = 0x07
    private static let maxPending = 4096

    private var pending: [UInt8] = []
    private let nonce: String?

    public init(nonce: String? = nil) {
        self.nonce = nonce
    }

    public mutating func feed(_ chunk: ArraySlice<UInt8>) -> [ShellEvent] {
        let bytes = pending + chunk
        pending = []
        var events: [ShellEvent] = []
        var out: [UInt8] = []

        func flush() {
            if !out.isEmpty { events.append(.output(out)); out = [] }
        }

        var i = 0
        while i < bytes.count {
            let byte = bytes[i]
            guard byte == Self.esc else { out.append(byte); i += 1; continue }
            guard i + 1 < bytes.count else { pending = Array(bytes[i...]); break }
            guard bytes[i + 1] == UInt8(ascii: "]") else { out.append(byte); i += 1; continue }

            switch Self.findTerminator(in: bytes, from: i + 2) {
            case .incomplete:
                if bytes.count - i > Self.maxPending {
                    out.append(byte); i += 1
                } else {
                    pending = Array(bytes[i...]); i = bytes.count
                }
            case .malformed(let end):
                // SwiftTerm ends an OSC at any ESC: a clipboard query cut short that way
                // would still be answered, so drop it (the ESC starts the next sequence).
                if Self.isClipboardQuery(Array(bytes[(i + 2)..<end])) {
                    flush()
                    i = end
                } else {
                    out.append(byte); i += 1
                }
            case let .found(end, length):
                let payload = Array(bytes[(i + 2)..<end])
                if let event = Self.event(for: payload, nonce: nonce) {
                    flush()
                    if case .some(let e) = event { events.append(e) }
                } else {
                    out.append(contentsOf: bytes[i..<(end + length)])
                }
                i = end + length
            }
        }
        flush()
        return events
    }

    private enum Terminator { case found(end: Int, length: Int), incomplete, malformed(end: Int) }

    private static func findTerminator(in bytes: [UInt8], from start: Int) -> Terminator {
        var j = start
        while j < bytes.count {
            if bytes[j] == bel { return .found(end: j, length: 1) }
            if bytes[j] == esc {
                guard j + 1 < bytes.count else { return .incomplete }
                return bytes[j + 1] == UInt8(ascii: "\\") ? .found(end: j, length: 2) : .malformed(end: j)
            }
            j += 1
        }
        return .incomplete
    }

    /// nil: not ours, pass through. `.some(nil)`: ours but produces no event.
    private static func event(for payload: [UInt8], nonce: String?) -> ShellEvent?? {
        if isClipboardQuery(payload) { return .some(nil) }
        guard let text = String(bytes: payload, encoding: .utf8), text.hasPrefix("6973;") else { return nil }
        var body = text.dropFirst(5)
        if let nonce {
            guard body.hasPrefix(nonce + ";") else { return .some(nil) }
            body = body.dropFirst(nonce.count + 1)
        }
        let fields = body.split(separator: ";", maxSplits: 1, omittingEmptySubsequences: false)
        let argument = fields.count > 1 ? String(fields[1]) : nil
        switch fields.first {
        case "A": return .some(.promptStart)
        case "C": return .some(.commandStart(command: argument.map(decode)))
        case "D": return .some(.commandEnd(exitCode: argument.flatMap { Int32($0) }))
        case "P": return .some(argument.map { .currentDirectory(decode($0)) })
        case "S": return .some(.lineSubmitted(command: argument.map(decode) ?? ""))
        case "E": return .some(.lineAborted(exitCode: argument.flatMap { Int32($0) }))
        case "T":
            guard let argument else { return .some(nil) }
            let parts = argument.split(separator: ";", maxSplits: 1, omittingEmptySubsequences: false)
            let path = parts.count > 1 ? decode(String(parts[1])) : ""
            return .some(.toolPath(tool: String(parts[0]), path: path.isEmpty ? nil : path))
        default: return .some(nil)
        }
    }

    /// `52 ; <targets> ; ?` asks the terminal to send the clipboard back as input. Control
    /// bytes are ignored, as SwiftTerm drops them inside an OSC string.
    private static func isClipboardQuery(_ raw: [UInt8]) -> Bool {
        let payload = raw.filter { $0 >= 0x20 }
        guard payload.count >= 4, payload[0] == UInt8(ascii: "5"), payload[1] == UInt8(ascii: "2"),
              payload[2] == UInt8(ascii: ";") else { return false }
        guard let sep = payload[3...].firstIndex(of: UInt8(ascii: ";")) else { return false }
        let data = payload[(sep + 1)...]
        return data.count == 1 && data.first == UInt8(ascii: "?")
    }

    private static func decode(_ s: String) -> String {
        s.removingPercentEncoding ?? s
    }
}
