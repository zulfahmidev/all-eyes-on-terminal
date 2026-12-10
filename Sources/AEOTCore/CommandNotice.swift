import Foundation

/// When to tell the user that a command finished (macOS notification) and what to say.
public enum CommandNotice {
    /// Commands shorter than this end while the user is still looking.
    public static let minimumDuration: TimeInterval = 10

    /// Only long commands, and only when the user isn't watching that tab.
    public static func shouldNotify(duration: TimeInterval, userIsWatchingTab: Bool) -> Bool {
        duration >= minimumDuration && !userIsWatchingTab
    }

    /// Title and body, e.g. "npm test failed" / "api-core · exit 1 · 2m 3s". The command is
    /// shown on one line and cut to 80 characters (it should already be redacted).
    public static func text(command: String?, exitCode: Int32?, duration: TimeInterval, tab: String) -> (title: String, body: String) {
        let oneLine = (command ?? "Command").split(whereSeparator: \.isNewline).joined(separator: " ")
            .trimmingCharacters(in: .whitespaces)
        let shown = oneLine.count > 80 ? String(oneLine.prefix(79)) + "\u{2026}" : oneLine
        let failed = exitCode.map { $0 != 0 } ?? false
        var facts = [tab]
        if let exitCode { facts.append("exit \(exitCode)") }
        facts.append(DurationFormat.string(duration))
        return ("\(shown.isEmpty ? "Command" : shown) \(failed ? "failed" : "finished")", facts.joined(separator: " \u{00B7} "))
    }
}
