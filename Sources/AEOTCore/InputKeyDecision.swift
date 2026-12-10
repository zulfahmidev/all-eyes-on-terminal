import Foundation


/// Keys the input box handles itself instead of plain text editing.
public enum InputKey: Equatable {
    case enter, shiftEnter, controlC, controlD, controlL, tab
    case up(atFirstLine: Bool)
    case down(atLastLine: Bool)
}

/// What the input box should do in response to an `InputKey`.
public enum InputAction: Equatable {
    case submit(bytes: [UInt8], recordHistory: Bool)
    case clearBox
    case sendToPTY([UInt8])
    case insertNewline
    case historyPrevious
    case historyNext
    /// Let the text view's default behaviour handle the key.
    case passThrough
    case ignore
}

public enum InputKeyDecision {
    public static func decide(_ key: InputKey, boxText: String, atPrompt: Bool) -> InputAction {
        switch key {
        case .enter:
            let isBlank = boxText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            return .submit(bytes: SubmitEncoder.encode(boxText, atPrompt: atPrompt),
                           recordHistory: atPrompt && !isBlank)
        case .shiftEnter:
            return .insertNewline
        case .controlC:
            if atPrompt && !boxText.isEmpty { return .clearBox }
            return .sendToPTY([3])
        case .controlD:
            return boxText.isEmpty ? .sendToPTY([4]) : .passThrough
        case .controlL:
            return .sendToPTY([12])
        case .tab:
            return .ignore
        case .up(let atFirstLine):
            return atFirstLine ? .historyPrevious : .passThrough
        case .down(let atLastLine):
            return atLastLine ? .historyNext : .passThrough
        }
    }
}
