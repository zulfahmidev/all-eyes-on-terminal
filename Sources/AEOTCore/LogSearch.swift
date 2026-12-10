import Foundation

/// Find in terminal output: matches per line, as UTF-16 ranges (what text views use).
public enum LogSearch {
    public struct Match: Equatable {
        public var line: Int
        public var range: NSRange

        public init(line: Int, range: NSRange) {
            self.line = line
            self.range = range
        }
    }

    public struct Result: Equatable {
        public var matches: [Match]
        /// Set when a regular expression doesn't compile.
        public var error: String?
    }

    /// The most time one search may take (it runs on the main thread while you type): a
    /// regular expression that backtracks badly is stopped instead of hanging the app.
    public static let timeLimit: TimeInterval = 0.3
    public static let tooSlowError = "Regular expression too slow"

    public static func find(_ query: String, in lines: [String], regex: Bool, caseSensitive: Bool,
                            timeLimit: TimeInterval = LogSearch.timeLimit) -> Result {
        guard !query.isEmpty else { return Result(matches: [], error: nil) }
        let pattern = regex ? query : NSRegularExpression.escapedPattern(for: query)
        let expression: NSRegularExpression
        do {
            expression = try NSRegularExpression(pattern: pattern, options: caseSensitive ? [] : [.caseInsensitive])
        } catch {
            return Result(matches: [], error: "Invalid regular expression")
        }
        var matches: [Match] = []
        let deadline = ProcessInfo.processInfo.systemUptime + timeLimit
        var timedOut = false
        for (i, line) in lines.enumerated() {
            let ns = line as NSString
            // .reportProgress calls back periodically even inside one long match attempt.
            expression.enumerateMatches(in: line, options: [.reportProgress], range: NSRange(location: 0, length: ns.length)) { m, _, stop in
                if let m, m.range.length > 0 { matches.append(Match(line: i, range: m.range)) }
                if ProcessInfo.processInfo.systemUptime > deadline { timedOut = true; stop.pointee = true }
            }
            if timedOut { return Result(matches: [], error: tooSlowError) }
        }
        return Result(matches: matches, error: nil)
    }
}

/// The filter of one block's output (Warp-like): only lines matching the query are shown,
/// or with `invert` only the lines that don't match.
public struct LineFilter: Equatable, Hashable {
    public var query: String
    public var regex: Bool
    public var caseSensitive: Bool
    public var invert: Bool

    public init(query: String = "", regex: Bool = false, caseSensitive: Bool = false, invert: Bool = false) {
        self.query = query; self.regex = regex; self.caseSensitive = caseSensitive; self.invert = invert
    }

    public var isActive: Bool { !query.isEmpty }

    /// Indices of the lines to show (all lines when the query is empty or invalid), and the
    /// regex error if any.
    public func apply(to lines: [String]) -> (indices: [Int], error: String?) {
        guard isActive else { return (Array(lines.indices), nil) }
        let result = LogSearch.find(query, in: lines, regex: regex, caseSensitive: caseSensitive)
        if let error = result.error { return (Array(lines.indices), error) }
        let matched = Set(result.matches.map(\.line))
        return (lines.indices.filter { matched.contains($0) != invert }, nil)
    }
}
