import Foundation


/// Commands submitted in one tab, browsed with ↑/↓ like a shell history.
public struct InputHistory {
    private var entries: [String] = []
    private var index: Int?
    private var draft = ""

    public init() {}

    /// Adds a command, skipping blanks and an immediate repeat of the last entry.
    public mutating func record(_ command: String) {
        resetNavigation()
        guard !command.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              entries.last != command else { return }
        entries.append(command)
    }

    /// Older entry, or nil when already at the oldest. Remembers `draft` on the first step back.
    public mutating func previous(current draft: String) -> String? {
        guard !entries.isEmpty else { return nil }
        guard let i = index else {
            self.draft = draft
            index = entries.count - 1
            return entries[entries.count - 1]
        }
        guard i > 0 else { return nil }
        index = i - 1
        return entries[i - 1]
    }

    /// Newer entry; past the newest it returns the saved draft, then nil.
    public mutating func next() -> String? {
        guard let i = index else { return nil }
        if i < entries.count - 1 {
            index = i + 1
            return entries[i + 1]
        }
        index = nil
        return draft
    }

    public mutating func resetNavigation() {
        index = nil
        draft = ""
    }
}
