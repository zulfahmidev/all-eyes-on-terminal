import Foundation

public struct AIMessage: Equatable {
    public enum Role: Equatable { case user, assistant }
    public var role: Role
    public var text: String

    public init(role: Role, text: String) {
        self.role = role
        self.text = text
    }
}

/// What is sent to a provider: a system prompt and the conversation (last = the user's).
public struct AIRequest: Equatable {
    public var system: String
    public var messages: [AIMessage]

    public init(system: String, messages: [AIMessage]) {
        self.system = system
        self.messages = messages
    }

    /// The conversation as one text (for Claude Code, which takes a single prompt).
    public func flattened() -> String {
        if messages.count == 1 { return messages[0].text }
        return messages.map { ($0.role == .user ? "User:\n" : "Assistant:\n") + $0.text }.joined(separator: "\n\n")
    }

    var size: Int { system.count + messages.reduce(0) { $0 + $1.text.count } }
}

/// One terminal block as plain text.
public struct BlockContext: Equatable {
    public var command: String?
    public var exitCode: Int32?
    public var duration: TimeInterval?
    public var directory: String?
    public var lines: [String]

    public init(command: String?, exitCode: Int32?, duration: TimeInterval?, directory: String?, lines: [String]) {
        self.command = command; self.exitCode = exitCode; self.duration = duration
        self.directory = directory; self.lines = lines
    }

    func rendered() -> String {
        var header = "$ " + (command ?? "(output before the first prompt)")
        var facts: [String] = []
        if let exitCode { facts.append("exit \(exitCode)") }
        if let duration { facts.append(String(format: "%.1fs", duration)) }
        if !facts.isEmpty { header += "  (" + facts.joined(separator: ", ") + ")" }
        return ([header] + lines).joined(separator: "\n")
    }
}

/// Text the user selected in a block's output.
public struct SelectionContext: Equatable {
    public var command: String?
    public var text: String

    public init(command: String?, text: String) {
        self.command = command
        self.text = text
    }

    func rendered() -> String {
        "From the output of $ " + (command ?? "(output before the first prompt)") + ":\n" + text
    }
}

public enum ChatPrompt {
    public static let maxBlocks = 20
    public static let maxLinesPerBlock = 120

    public static let system = """
    You are the assistant built into AEOT, a macOS terminal. You explain terminal output: \
    commands, their logs, errors and what they mean. You only know the terminal output \
    included in the user's message, which may be none: the user chooses what to share. You \
    cannot read files, run commands or browse the web, so never claim to have done so. If \
    the question needs output that wasn't shared, say so briefly and suggest selecting the \
    block(s) or text in AEOT and asking again. Answer in the language the user writes in. \
    Be concise; use short paragraphs or lists, and Markdown code blocks for commands or code.
    """

    /// - Parameters:
    ///   - recent: the tab's recent blocks, only when the user allowed sharing them.
    ///   - attached: blocks the user picked (sent whole, trimmed last).
    ///   - selection: text the user selected (sent instead of whole blocks).
    public static func build(folder: String?, branch: String?, recent: [BlockContext], attached: [BlockContext],
                             selection: SelectionContext? = nil, history: [AIMessage], question: String,
                             budget: Int) -> AIRequest {
        var recent = Array(recent.filter { !attached.contains($0) }.suffix(maxBlocks))
            .map { b -> BlockContext in var b = b; b.lines = Array(b.lines.suffix(maxLinesPerBlock)); return b }
        var turns = history
        var focus = attached
        var selected = selection

        func make() -> AIRequest {
            var parts: [String] = ["Terminal tab"]
            if let folder { parts.append("Folder: \(folder)") }
            if let branch { parts.append("Branch: \(branch)") }
            var text = parts.joined(separator: "\n")
            if !recent.isEmpty {
                text += "\n\nRecent blocks (oldest first):\n\n" + recent.map { $0.rendered() }.joined(separator: "\n\n")
            }
            if !focus.isEmpty {
                text += (focus.count == 1 ? "\n\nThe block the question is about:\n\n" : "\n\nThe blocks the question is about:\n\n")
                    + focus.map { $0.rendered() }.joined(separator: "\n\n")
            }
            if let selected {
                text += "\n\nThe text the question is about (selected by the user):\n\n" + selected.rendered()
            }
            if recent.isEmpty, focus.isEmpty, selected == nil {
                text += "\n\nNo terminal output is shared for this question."
            }
            text += "\n\nQuestion: \(question)"
            return AIRequest(system: system, messages: turns + [AIMessage(role: .user, text: text)])
        }

        var request = make()
        while request.size > budget {
            if !recent.isEmpty {
                recent.removeFirst()
            } else if !turns.isEmpty {
                // Drop the oldest turn; the conversation must still start with the user.
                turns.removeFirst()
                while turns.first?.role == .assistant { turns.removeFirst() }
            } else if let i = focus.firstIndex(where: { !$0.lines.isEmpty }) {
                // Keep the tail (where errors usually are).
                let over = request.size - budget
                var dropped = 0, n = 0
                while n < focus[i].lines.count - 1, dropped < over { dropped += focus[i].lines[n].count + 1; n += 1 }
                if n > 0 {
                    focus[i].lines.removeFirst(n)
                } else if let last = focus[i].lines.last, last.count > over {
                    // One line left (e.g. minified JSON printed as one line): keep its end.
                    focus[i].lines[focus[i].lines.count - 1] = String(last.suffix(last.count - over))
                } else {
                    focus[i].lines.removeFirst()
                }
            } else if var sel = selected, !sel.text.isEmpty {
                // Keep the end of the selection.
                let over = request.size - budget
                sel.text = String(sel.text.suffix(max(sel.text.count - over, 0)))
                selected = sel
            } else {
                break
            }
            request = make()
        }
        return request
    }
}

public enum CommitPrompt {
    public static let maxDiffChars = 40_000

    public static let system = """
    You write git commit messages. Reply with the commit message only — no explanations, \
    no code fences. First line: a concise summary of at most 72 characters, in the style \
    of the recent subjects when given (e.g. "feat: …", "fix: …"). Add a blank line and a \
    short body only when the change needs explaining.
    """

    /// The message without surrounding whitespace or a Markdown code fence.
    public static func clean(_ text: String) -> String {
        var lines = text.trimmingCharacters(in: .whitespacesAndNewlines).components(separatedBy: "\n")
        if lines.first?.hasPrefix("```") == true { lines.removeFirst() }
        if lines.last?.trimmingCharacters(in: .whitespaces) == "```" { lines.removeLast() }
        return lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func build(diff: String, untracked: [String], recentSubjects: [String], budget: Int = maxDiffChars) -> AIRequest {
        var text = "Write a commit message for these changes."
        if !recentSubjects.isEmpty {
            text += "\n\nRecent commit subjects (for style):\n" + recentSubjects.map { "- " + $0 }.joined(separator: "\n")
        }
        if !untracked.isEmpty { text += "\n\nUntracked: " + untracked.joined(separator: ", ") }
        let room = max(budget - text.count - 40, 1_000)
        let shown = diff.count > room ? String(diff.prefix(room)) + "\n… (diff truncated)" : diff
        text += "\n\nDiff:\n" + shown
        return AIRequest(system: system, messages: [AIMessage(role: .user, text: text)])
    }
}
