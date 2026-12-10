import Foundation

/// Why a block that was running is saved as stopped.
public enum StopReason: String, Codable, Sendable {
    /// `windowClosed`: the last window closed while AEOT kept running.
    case quit, workspaceClosed, windowClosed
}

/// One block as saved to disk with its tab (rendered lines, not raw output).
public struct SavedBlock: Equatable, Sendable {
    public var key: String
    public var command: String?
    public var directory: String?
    public var duration: TimeInterval?
    public var exitCode: Int32?
    public var isFailed: Bool
    /// Set when the block was still running when it was saved for the last time.
    public var stopped: StopReason?
    public var hiddenLineCount: Int
    public var lines: [StyledLine]
    /// Per line: it continues the line before it (see `SoftWrap`).
    public var continues: [Bool]

    /// `continues` is padded or cut to one flag per line.
    public init(key: String, command: String?, directory: String?, duration: TimeInterval?, exitCode: Int32?,
                isFailed: Bool, stopped: StopReason?, hiddenLineCount: Int, lines: [StyledLine], continues: [Bool] = []) {
        self.key = key; self.command = command; self.directory = directory; self.duration = duration
        self.exitCode = exitCode; self.isFailed = isFailed; self.stopped = stopped
        self.hiddenLineCount = hiddenLineCount; self.lines = lines
        self.continues = Array(continues.prefix(lines.count)) + Array(repeating: false, count: max(0, lines.count - continues.count))
    }
}

/// Bounds for block files read back from disk (they are untrusted input).
public enum SavedBlockLimits {
    public static let maxBlocks = 500
    public static let maxLines = 1000
    public static let maxLineLength = 4096
    public static let maxStyles = 256
    public static let maxFileBytes = 32 << 20
}

/// Block files: JSON with a style table and lines of `[text, styleIndex]` runs.
public enum SavedBlockCodec {
    public static func encode(_ block: SavedBlock) throws -> Data {
        var styles: [WireStyle] = []
        var index: [StyledRun: Int] = [:]
        let lines: [[WireRun]] = block.lines.map { line in
            line.map { run in
                let key = run.style
                let i = index[key] ?? {
                    styles.append(WireStyle(run))
                    index[key] = styles.count - 1
                    return styles.count - 1
                }()
                return WireRun(text: run.text, style: i)
            }
        }
        let wrap = block.continues.indices.filter { block.continues[$0] && $0 < block.lines.count }
        let file = WireBlock(v: 1, key: block.key, cmd: block.command, dir: block.directory, dur: block.duration,
                             exit: block.exitCode, failed: block.isFailed, stopped: block.stopped,
                             hidden: block.hiddenLineCount, styles: styles, lines: lines,
                             wrap: wrap.isEmpty ? nil : WireIndices(values: wrap))
        return try JSONEncoder().encode(file)
    }

    /// nil for anything malformed or over the limits.
    public static func decode(_ data: Data) -> SavedBlock? {
        guard data.count <= SavedBlockLimits.maxFileBytes,
              let file = try? JSONDecoder().decode(WireBlock.self, from: data),
              file.v == 1, file.hidden >= 0,
              file.styles.count <= SavedBlockLimits.maxStyles,
              file.lines.count <= SavedBlockLimits.maxLines else { return nil }
        var styles: [StyledRun] = []
        for s in file.styles {
            guard let run = s.run else { return nil }
            styles.append(run)
        }
        var lines: [StyledLine] = []
        lines.reserveCapacity(file.lines.count)
        for wire in file.lines {
            var length = 0
            var line: StyledLine = []
            for r in wire {
                guard r.style >= 0, r.style < styles.count else { return nil }
                // An overlong row is cut, not fatal: one huge row shouldn't cost the block.
                let room = SavedBlockLimits.maxLineLength - length
                guard room > 0 else { continue }
                let text = r.text.utf16.count <= room ? r.text : Self.prefix(r.text, utf16: room)
                length += text.utf16.count
                var run = styles[r.style]
                run.text = text
                line.append(run)
            }
            lines.append(line)
        }
        // Continuation flags only change how copied text is joined: bad ones are dropped.
        var continues = [Bool](repeating: false, count: lines.count)
        for i in file.wrap?.values ?? [] where i > 0 && i < lines.count { continues[i] = true }
        return SavedBlock(key: file.key, command: file.cmd, directory: file.dir, duration: file.dur, exitCode: file.exit,
                          isFailed: file.failed, stopped: file.stopped, hiddenLineCount: file.hidden, lines: lines,
                          continues: continues)
    }

    /// The longest prefix of whole characters that fits in `limit` UTF-16 units.
    private static func prefix(_ text: String, utf16 limit: Int) -> String {
        var used = 0
        var end = text.startIndex
        for ch in text {
            let n = ch.utf16.count
            guard used + n <= limit else { break }
            used += n
            end = text.index(after: end)
        }
        return String(text[..<end])
    }

    // MARK: - Wire format

    private struct WireBlock: Codable {
        var v: Int
        var key: String
        var cmd: String?
        var dir: String?
        var dur: Double?
        var exit: Int32?
        var failed: Bool
        var stopped: StopReason?
        var hidden: Int
        var styles: [WireStyle]
        var lines: [[WireRun]]
        /// Indices of the lines that continue the line before them (absent: none).
        var wrap: WireIndices?
    }

    /// A list of line indices; anything else reads as an empty list (older or damaged
    /// files still load).
    private struct WireIndices: Codable {
        var values: [Int]

        init(values: [Int]) { self.values = values }

        init(from decoder: Decoder) throws {
            values = (try? decoder.singleValueContainer().decode([Int].self)) ?? []
        }

        func encode(to encoder: Encoder) throws {
            var c = encoder.singleValueContainer()
            try c.encode(values)
        }
    }

    /// `["text", styleIndex]`.
    private struct WireRun: Codable {
        var text: String
        var style: Int

        init(text: String, style: Int) { self.text = text; self.style = style }

        init(from decoder: Decoder) throws {
            var c = try decoder.unkeyedContainer()
            text = try c.decode(String.self)
            style = try c.decode(Int.self)
        }

        func encode(to encoder: Encoder) throws {
            var c = encoder.unkeyedContainer()
            try c.encode(text)
            try c.encode(style)
        }
    }

    /// Colours: `"d"` (default), `[n]` (ANSI 0–255) or `[r, g, b]`.
    private struct WireStyle: Codable {
        var fg: [Int]?
        var bg: [Int]?
        var b, i, u, inv, dim: Bool?

        init(_ run: StyledRun) {
            fg = Self.wire(run.fg); bg = Self.wire(run.bg)
            b = run.bold ? true : nil; i = run.italic ? true : nil; u = run.underline ? true : nil
            inv = run.inverse ? true : nil; dim = run.dim ? true : nil
        }

        var run: StyledRun? {
            guard let fg = Self.color(fg), let bg = Self.color(bg) else { return nil }
            return StyledRun(text: "", fg: fg, bg: bg, bold: b ?? false, italic: i ?? false, underline: u ?? false,
                             inverse: inv ?? false, dim: dim ?? false)
        }

        private static func wire(_ c: TermColor) -> [Int]? {
            switch c {
            case .defaultColor: nil
            case .ansi(let n): [Int(n)]
            case .rgb(let r, let g, let b): [Int(r), Int(g), Int(b)]
            }
        }

        /// nil when invalid; a missing value is the default colour.
        private static func color(_ v: [Int]?) -> TermColor? {
            guard let v else { return .defaultColor }
            guard v.allSatisfy({ (0...255).contains($0) }) else { return nil }
            switch v.count {
            case 1: return .ansi(UInt8(v[0]))
            case 3: return .rgb(UInt8(v[0]), UInt8(v[1]), UInt8(v[2]))
            default: return nil
            }
        }
    }
}
