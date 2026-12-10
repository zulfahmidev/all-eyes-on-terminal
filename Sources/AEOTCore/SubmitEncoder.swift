import Foundation

/// Turns the input box's text into the bytes written to the PTY on Enter.
public enum SubmitEncoder {
    private static let pasteStart = "\u{1b}[200~"
    private static let pasteEnd = "\u{1b}[201~"

    /// - At the prompt, a multi-line command (or one with control characters such as TAB,
    ///   which the line editor would act on) is sent as one bracketed paste, so the shell
    ///   takes it literally and runs it as a unit. ESC characters are stripped inside it so the text cannot end
    ///   the paste early.
    /// - For a running program, each line is sent followed by a carriage return.
    public static func encode(_ text: String, atPrompt: Bool) -> [UInt8] {
        var normalized = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        while normalized.hasSuffix("\n") { normalized.removeLast() }

        let hasControl = normalized.unicodeScalars.contains { $0.value < 0x20 && $0 != "\n" }
        guard normalized.contains("\n") || (atPrompt && hasControl) else {
            return Array((normalized + "\r").utf8)
        }
        if atPrompt {
            let safe = normalized.replacingOccurrences(of: "\u{1b}", with: "")
            return Array((pasteStart + safe + pasteEnd + "\r").utf8)
        }
        return Array((normalized.replacingOccurrences(of: "\n", with: "\r") + "\r").utf8)
    }
}
