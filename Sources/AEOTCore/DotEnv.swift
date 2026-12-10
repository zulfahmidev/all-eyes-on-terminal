import Foundation

/// Reads `.env` files: `KEY=value`, `export KEY=value`, double-quoted values with
/// `\n \" \\` escapes, single-quoted literal values, `#` comments. Values are literal —
/// no `$VAR` expansion.
public enum DotEnvParser {
    public static func parse(_ text: String) -> (pairs: [(String, String)], skipped: Int) {
        var pairs: [(String, String)] = []
        var skipped = 0
        // "\r\n" is a single Character in Swift, so normalise line endings first.
        let withoutBOM = text.hasPrefix("\u{FEFF}") ? String(text.dropFirst()) : text
        let normalized = withoutBOM.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        for rawLine in normalized.split(separator: "\n", omittingEmptySubsequences: false) {
            var line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty || line.hasPrefix("#") { continue }
            if line.hasPrefix("export ") { line = String(line.dropFirst("export ".count)).trimmingCharacters(in: .whitespaces) }
            guard let eq = line.firstIndex(of: "=") else { skipped += 1; continue }
            let key = line[..<eq].trimmingCharacters(in: .whitespaces)
            guard EnvName.isValid(key), let value = parseValue(String(line[line.index(after: eq)...])) else {
                skipped += 1
                continue
            }
            pairs.append((key, value))
        }
        return (pairs, skipped)
    }

    /// nil when a quoted value is not closed.
    private static func parseValue(_ raw: String) -> String? {
        let text = raw.drop { $0 == " " || $0 == "\t" }
        if text.first == "\"" {
            var out = ""
            var i = text.index(after: text.startIndex)
            while i < text.endIndex {
                let c = text[i]
                if c == "\"" { return out }
                if c == "\\", text.index(after: i) < text.endIndex {
                    let next = text[text.index(after: i)]
                    switch next {
                    case "n": out.append("\n")
                    case "\"": out.append("\"")
                    case "\\": out.append("\\")
                    default: out.append("\\"); out.append(next)
                    }
                    i = text.index(i, offsetBy: 2)
                    continue
                }
                out.append(c)
                i = text.index(after: i)
            }
            return nil
        }
        if text.first == "'" {
            let body = text.dropFirst()
            guard let end = body.firstIndex(of: "'") else { return nil }
            return String(body[..<end])
        }
        var value = String(text)
        if let comment = value.range(of: " #") ?? value.range(of: "\t#") { value = String(value[..<comment.lowerBound]) }
        return value.trimmingCharacters(in: .whitespaces)
    }
}

/// Writes `.env` text that `DotEnvParser` (and common dotenv tools) read back as the same
/// values: simple values unquoted, others double-quoted with `\\ \" \n` escapes.
public enum DotEnvWriter {
    public static func write(_ pairs: [(String, String)], header: String? = nil) -> String {
        var lines: [String] = header.map { ["# " + $0] } ?? []
        for (name, value) in pairs where EnvName.isValid(name) {
            lines.append(name + "=" + quoted(value))
        }
        return lines.joined(separator: "\n") + "\n"
    }

    static func quoted(_ value: String) -> String {
        let plain = value.unicodeScalars.allSatisfy {
            $0.isASCII && (CharacterSet.alphanumerics.contains($0) || "_./:@,+%=-".unicodeScalars.contains($0))
        }
        if plain { return value }
        let escaped = value.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\r\n", with: "\\n")
            .replacingOccurrences(of: "\n", with: "\\n")
            .replacingOccurrences(of: "\r", with: "\\n")
        return "\"" + escaped + "\""
    }
}

/// Merges imported pairs into a variable list.
public enum EnvImport {
    /// New names are appended; for existing names the value is added (if new) and made
    /// active. Returns how many distinct variables were imported.
    @discardableResult
    public static func merge(_ pairs: [(String, String)], into variables: inout [EnvVariable]) -> Int {
        var names = Set<String>()
        for (name, value) in pairs {
            names.insert(name)
            if let i = variables.firstIndex(where: { $0.name == name }) {
                variables[i].add(value: value, select: true)
            } else {
                variables.append(EnvVariable(name: name, values: [value]))
            }
        }
        return names.count
    }
}
