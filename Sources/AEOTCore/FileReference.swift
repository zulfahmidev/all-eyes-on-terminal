import Foundation

/// A file path printed in terminal output, optionally with a line and column, e.g.
/// `src/product.js:123:12` or `/Users/me/app/x.ts:7` (⌘-click opens it in the editor).
public struct FileReference: Equatable {
    public var path: String
    public var line: Int?
    public var column: Int?

    public init(path: String, line: Int? = nil, column: Int? = nil) {
        self.path = path; self.line = line; self.column = column
    }

    /// Characters that end a path token (stack traces wrap paths in parentheses, quotes…).
    static let delimiters = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "()[]{}<>\"'`,;|"))

    /// The reference in `line` under the UTF-16 offset `offset`, if the word there looks like a path.
    public static func find(in line: String, at offset: Int) -> FileReference? {
        token(in: line, at: offset).flatMap(parse)
    }

    /// The web link (http / https only) in `line` under `offset`, e.g. a dev server's
    /// "http://localhost:3000/" (trailing punctuation is not part of it).
    public static func webLink(in line: String, at offset: Int) -> URL? {
        guard var text = token(in: line, at: offset) else { return nil }
        while let last = text.last, ".,:;!?".contains(last) { text.removeLast() }
        let lower = text.lowercased()
        guard lower.hasPrefix("http://") || lower.hasPrefix("https://"),
              !text.unicodeScalars.contains(where: { $0.value < 0x20 || $0.value == 0x7f }),
              let url = URL(string: text), let host = url.host, !host.isEmpty,
              let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else { return nil }
        return url
    }

    /// The word (between delimiters) under the UTF-16 offset.
    static func token(in line: String, at offset: Int) -> String? {
        let ns = line as NSString
        guard offset >= 0, offset <= ns.length, ns.length > 0 else { return nil }
        func isDelimiter(_ i: Int) -> Bool {
            guard let scalar = Unicode.Scalar(ns.character(at: i)) else { return true }
            return delimiters.contains(scalar)
        }
        var start = min(offset, ns.length - 1)
        if isDelimiter(start) { return nil }
        var end = start
        while start > 0, !isDelimiter(start - 1) { start -= 1 }
        while end + 1 < ns.length, !isDelimiter(end + 1) { end += 1 }
        return ns.substring(with: NSRange(location: start, length: end - start + 1))
    }

    /// Parses one token: `path`, `path:line` or `path:line:column`.
    public static func parse(_ token: String) -> FileReference? {
        var text = token
        while let last = text.last, ".:".contains(last) { text.removeLast() }
        if text.hasPrefix("file://") { text = String(text.dropFirst("file://".count)) }
        // Other URLs (http://…, webpack://…) aren't files.
        if text.contains("://") { return nil }
        var parts = text.components(separatedBy: ":")
        var numbers: [Int] = []
        while parts.count > 1, numbers.count < 2, let last = parts.last, !last.isEmpty, last.allSatisfy(\.isASCII),
              let n = Int(last), n > 0 {
            numbers.insert(n, at: 0)
            parts.removeLast()
        }
        let path = parts.joined(separator: ":")
        // Must look like a file: a folder separator or an extension, and no control characters.
        guard !path.isEmpty, path.contains("/") || path.contains("."), path != ".", path != "..",
              !path.unicodeScalars.contains(where: { $0.value < 0x20 || $0.value == 0x7f }) else { return nil }
        return FileReference(path: path, line: numbers.first, column: numbers.count > 1 ? numbers[1] : nil)
    }

    /// The absolute path: `~` expanded, relative paths taken from `directory`.
    public func resolved(in directory: String?, home: String) -> String {
        var p = path
        if p == "~" || p.hasPrefix("~/") { p = home + p.dropFirst() }
        if !p.hasPrefix("/") {
            guard let directory else { return p }
            p = (directory as NSString).appendingPathComponent(p)
        }
        return (p as NSString).standardizingPath
    }
}

/// Text from an AI answer put into the command box by "Insert": the user still reviews it and
/// presses Enter. Control characters (which could act as keys or hide text) and bidi controls
/// (which can make code read differently than it runs) are removed.
public enum InsertText {
    public static func clean(_ text: String) -> String {
        let unified = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        var scalars = String.UnicodeScalarView()
        for s in unified.unicodeScalars {
            switch s.value {
            case 0x0A: scalars.append(s)
            case 0x09: scalars.append(" ")
            case 0x00...0x1F, 0x7F...0x9F: continue
            case 0x200E, 0x200F, 0x202A...0x202E, 0x2066...0x2069: continue
            default: scalars.append(s)
            }
        }
        return String(scalars).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
