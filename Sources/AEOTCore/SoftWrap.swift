import Foundation

/// Block output is stored as rows of the terminal's width. A long line (a JSON object, a
/// URL) fills several rows; `continues[i]` is true when row `i` is the rest of row `i - 1`
/// (the terminal wrapped it, the program printed no newline). Copied text glues those rows
/// back together so it reads as the program printed it.
public enum SoftWrap {
    /// The rows as text: a newline between rows, except before a continuation.
    public static func join(_ lines: [String], continues: [Bool]) -> String {
        var out = ""
        for (i, line) in lines.enumerated() {
            if i > 0, !(continues.indices.contains(i) && continues[i]) { out.append("\n") }
            out.append(line)
        }
        return out
    }

    /// Where the newlines that only mark a wrap are, in the rows joined by "\n"
    /// (`lineLengths` in UTF-16 units).
    public static func softBreaks(lineLengths: [Int], continues: [Bool]) -> IndexSet {
        var result = IndexSet()
        var offset = 0
        for (i, length) in lineLengths.enumerated() {
            if i > 0, continues.indices.contains(i), continues[i] { result.insert(offset - 1) }
            offset += length + 1
        }
        return result
    }

    /// The text of `ranges` of `string` without the soft breaks; several ranges are joined
    /// by newlines. Ranges outside the string are skipped.
    public static func text(_ string: NSString, ranges: [NSRange], softBreaks: IndexSet) -> String {
        ranges.filter { $0.length > 0 && $0.location >= 0 && NSMaxRange($0) <= string.length }.map { range in
            var part = ""
            var start = range.location
            // Only actual newlines are dropped (a break out of step with the text keeps it).
            for b in softBreaks.integersInRange(range.location..<NSMaxRange(range)) where string.character(at: b) == 10 {
                part += string.substring(with: NSRange(location: start, length: b - start))
                start = b + 1
            }
            part += string.substring(with: NSRange(location: start, length: NSMaxRange(range) - start))
            return part
        }.joined(separator: "\n")
    }

    /// The flags for the rows a filter shows (`indices` into all rows, ascending): a row
    /// only continues the one shown above it when that is the row it really continues.
    public static func filtered(_ continues: [Bool], indices: [Int]) -> [Bool] {
        indices.enumerated().map { j, i in
            j > 0 && indices[j - 1] == i - 1 && continues.indices.contains(i) && continues[i]
        }
    }
}

private extension IndexSet {
    func integersInRange(_ range: Range<Int>) -> [Int] { Array(self[indexRange(in: range)]) }
}
