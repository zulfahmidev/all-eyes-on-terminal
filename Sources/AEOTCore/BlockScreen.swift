import Foundation
import SwiftTerm

public enum TermColor: Hashable {
    case defaultColor
    case ansi(UInt8)
    case rgb(UInt8, UInt8, UInt8)
}

public struct StyledRun: Hashable {
    public var text: String
    public var fg: TermColor
    public var bg: TermColor
    public var bold = false
    public var italic = false
    public var underline = false
    public var inverse = false
    public var dim = false

    public init(text: String, fg: TermColor, bg: TermColor, bold: Bool = false, italic: Bool = false,
                underline: Bool = false, inverse: Bool = false, dim: Bool = false) {
        self.text = text; self.fg = fg; self.bg = bg
        self.bold = bold; self.italic = italic; self.underline = underline; self.inverse = inverse; self.dim = dim
    }

    /// The run's style alone (its text emptied), e.g. as a cache key.
    public var style: StyledRun {
        var copy = self
        copy.text = ""
        return copy
    }

    func sameStyle(as other: StyledRun) -> Bool {
        fg == other.fg && bg == other.bg && bold == other.bold && italic == other.italic
            && underline == other.underline && inverse == other.inverse && dim == other.dim
    }
}

public typealias StyledLine = [StyledRun]

/// Emulates a terminal for one block's output (colours, \r, cursor moves) and exposes
/// the result as styled lines. Not thread-safe: use each instance from one queue.
public final class BlockScreen {
    private let terminal: Terminal
    private let sink = NullDelegate()

    /// `scrollback` bounds memory: lines older than that are dropped (only counted).
    public init(cols: Int, scrollback: Int = 1_000) {
        let options = TerminalOptions(cols: max(cols, 10), rows: 50, convertEol: false, scrollback: scrollback)
        terminal = Terminal(delegate: sink, options: options)
    }

    public func feed(_ bytes: [UInt8]) {
        terminal.feed(byteArray: bytes)
    }

    public func resize(cols: Int) {
        terminal.resize(cols: max(cols, 10), rows: terminal.rows)
    }

    public var lines: [StyledLine] { lines(limit: .max).lines }

    /// The last `limit` non-empty-trailing lines, whether each continues the line before it
    /// (a long line wrapped at the terminal width, see `SoftWrap`), and how many lines there
    /// are in total (including lines already dropped from the scrollback).
    /// Only the returned lines are styled, so the cost is bounded by `limit`.
    public func lines(limit: Int) -> (lines: [StyledLine], continues: [Bool], total: Int) {
        let buffer = terminal.buffer
        let base = buffer.totalLinesTrimmed
        var count = buffer.yDisp + terminal.rows
        // Drop trailing blank lines (at most the screen height).
        while count > 0, let line = terminal.getScrollInvariantLine(row: base + count - 1),
              contentEnd(line) == 0 {
            count -= 1
        }
        let start = max(0, count - max(limit, 0))
        var result: [StyledLine] = []
        var continues: [Bool] = []
        result.reserveCapacity(count - start)
        continues.reserveCapacity(count - start)
        for i in start..<count {
            guard let line = terminal.getScrollInvariantLine(row: base + i) else { continue }
            // A row the next one continues keeps its trailing spaces: they are part of the
            // text, at the point where it was wrapped.
            let wrapsOn = i + 1 < count && terminal.getScrollInvariantLine(row: base + i + 1)?.isWrapped == true
            result.append(styledLine(line, keepSpaces: wrapsOn))
            continues.append(line.isWrapped)
        }
        return (result, continues, base + count)
    }

    /// Number of leading cells worth showing: trailing blanks with a default background
    /// (and not inverse) are dropped.
    /// `keepSpaces`: only never-written cells count as blank, not printed spaces.
    private func contentEnd(_ line: BufferLine, keepSpaces: Bool = false) -> Int {
        var end = min(line.count, terminal.cols)
        while end > 0 {
            let cell = line[end - 1]
            let ch = terminal.getCharacter(for: cell)
            let blank = (ch == "\u{0}" || ch == " " && !keepSpaces) && cell.width != 0
            guard blank, Self.color(cell.attribute.bg) == .defaultColor, !cell.attribute.style.contains(.inverse) else { break }
            end -= 1
        }
        return end
    }

    private func styledLine(_ line: BufferLine, keepSpaces: Bool) -> StyledLine {
        let end = contentEnd(line, keepSpaces: keepSpaces)
        var runs: StyledLine = []
        var text = ""
        var current: StyledRun?
        var lastAttribute: Attribute?
        for col in 0..<end {
            let cell = line[col]
            if cell.width == 0 { continue }
            let attr = cell.attribute
            if attr != lastAttribute {
                lastAttribute = attr
                let style = Self.run(for: attr)
                if let cur = current, !cur.sameStyle(as: style) {
                    var finished = cur
                    finished.text = text
                    runs.append(finished)
                    text = ""
                    current = style
                } else if current == nil {
                    current = style
                }
            }
            // Emoji and combined characters live in the terminal's side table.
            let ch = terminal.getCharacter(for: cell)
            text.append(ch == "\u{0}" ? " " : ch)
        }
        if var cur = current, !text.isEmpty {
            cur.text = text
            runs.append(cur)
        }
        return runs
    }

    private static func run(for attr: Attribute) -> StyledRun {
        StyledRun(text: "", fg: color(attr.fg), bg: color(attr.bg),
                  bold: attr.style.contains(.bold), italic: attr.style.contains(.italic),
                  underline: attr.style.contains(.underline), inverse: attr.style.contains(.inverse),
                  dim: attr.style.contains(.dim))
    }

    private static func color(_ c: Attribute.Color) -> TermColor {
        switch c {
        case .ansi256(let code): .ansi(code)
        case .trueColor(let r, let g, let b): .rgb(r, g, b)
        default: .defaultColor
        }
    }
}

private final class NullDelegate: TerminalDelegate {
    func send(source: Terminal, data: ArraySlice<UInt8>) {}
}
