import AppKit
import AEOTCore

/// The command input box. Plain macOS text editing (click to place the caret, arrows,
/// selection, ⌥/⌘ navigation) comes from NSTextView; a few keys are routed to the shell.
final class InputTextView: NSTextView {
    weak var session: TerminalSession?
    /// Called whenever the text changes, so the box can resize.
    var onTextChange: (() -> Void)?

    static let inputFont = NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)

    convenience init() {
        let storage = NSTextStorage()
        let layout = NSLayoutManager()
        storage.addLayoutManager(layout)
        let container = NSTextContainer(size: NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
        container.widthTracksTextView = true
        container.lineFragmentPadding = 0
        layout.addTextContainer(container)
        self.init(frame: .zero, textContainer: container)
        configure()
    }

    private func configure() {
        isRichText = false
        importsGraphics = false
        allowsUndo = true
        isAutomaticQuoteSubstitutionEnabled = false
        isAutomaticDashSubstitutionEnabled = false
        isAutomaticTextReplacementEnabled = false
        isAutomaticSpellingCorrectionEnabled = false
        isContinuousSpellCheckingEnabled = false
        isGrammarCheckingEnabled = false
        isAutomaticLinkDetectionEnabled = false
        smartInsertDeleteEnabled = false
        font = Self.inputFont
        typingAttributes = [.font: Self.inputFont, .foregroundColor: NSColor.labelColor]
        textColor = .labelColor
        drawsBackground = false
        backgroundColor = .clear
        insertionPointColor = .controlAccentColor
        textContainerInset = .zero
        isVerticallyResizable = true
        isHorizontallyResizable = false
        autoresizingMask = [.width]
        maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
    }

    override func didChangeText() {
        super.didChangeText()
        onTextChange?()
        updateSuggestion()
    }

    // MARK: Inline suggestion

    /// The part of the suggestion after what's typed, drawn in grey after the caret.
    private(set) var suggestionSuffix = "" {
        didSet { if suggestionSuffix != oldValue { needsDisplay = true } }
    }

    /// What the current suggestion was computed for: typing calls `updateSuggestion` from
    /// both the text change and the caret move, and the lookup scans the history.
    private var suggestionKey: (text: String, caret: Int, directory: String?)?

    func updateSuggestion(force: Bool = false) {
        let key = (text: string, caret: selectedRange().location, directory: session?.currentDirectory)
        if !force, let last = suggestionKey, last == key, selectedRange().length == 0 { return }
        suggestionKey = key
        let caretAtEnd = selectedRange().length == 0 && selectedRange().location == (string as NSString).length
        guard caretAtEnd, !hasMarkedText(), let session,
              let full = session.suggestion(for: string), full.hasPrefix(string) else {
            suggestionSuffix = ""
            return
        }
        suggestionSuffix = String(full.dropFirst(string.count))
    }

    /// Accepts the suggestion; returns false when there is none.
    @discardableResult
    func acceptSuggestion() -> Bool {
        guard !suggestionSuffix.isEmpty else { return false }
        insertText(suggestionSuffix, replacementRange: selectedRange())
        return true
    }

    override func setSelectedRange(_ charRange: NSRange, affinity: NSSelectionAffinity, stillSelecting: Bool) {
        super.setSelectedRange(charRange, affinity: affinity, stillSelecting: stillSelecting)
        if !stillSelecting { updateSuggestion() }
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard !suggestionSuffix.isEmpty, let layout = layoutManager, let container = textContainer else { return }
        var origin = textContainerOrigin
        let length = (string as NSString).length
        if length > 0 {
            let glyphs = layout.glyphRange(forCharacterRange: NSRange(location: length - 1, length: 1), actualCharacterRange: nil)
            let rect = layout.boundingRect(forGlyphRange: glyphs, in: container)
            origin = NSPoint(x: origin.x + rect.maxX, y: origin.y + rect.minY)
        }
        let attrs: [NSAttributedString.Key: Any] = [.font: Self.inputFont, .foregroundColor: NSColor.tertiaryLabelColor]
        NSAttributedString(string: suggestionSuffix, attributes: attrs).draw(at: origin)
    }

    override func keyDown(with event: NSEvent) {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if flags == .control, event.charactersIgnoringModifiers?.lowercased() == "r", let session {
            session.openHistorySearch()
            return
        }
        if flags == .control, let key = event.charactersIgnoringModifiers?.lowercased() {
            let mapped: InputKey? = switch key {
            case "c": .controlC
            case "d": .controlD
            case "l": .controlL
            default: nil
            }
            if let mapped, handle(mapped) { return }
        }
        super.keyDown(with: event)
    }

    override func doCommand(by selector: Selector) {
        let key: InputKey?
        switch selector {
        case #selector(insertNewline(_:)):
            let shift = NSApp.currentEvent?.modifierFlags.contains(.shift) ?? false
            key = shift ? .shiftEnter : .enter
        case #selector(insertLineBreak(_:)), #selector(insertNewlineIgnoringFieldEditor(_:)):
            key = .shiftEnter
        case #selector(moveUp(_:)):
            key = .up(atFirstLine: !textBeforeCaret.contains("\n"))
        case #selector(moveDown(_:)):
            key = .down(atLastLine: !textAfterCaret.contains("\n"))
        case #selector(insertTab(_:)):
            if acceptSuggestion() { return }
            key = .tab
        case #selector(moveRight(_:)), #selector(moveToEndOfLine(_:)), #selector(moveToRightEndOfLine(_:)):
            // → / ⌘→ at the end of the text takes the suggestion.
            if selectedRange().location == (string as NSString).length, acceptSuggestion() { return }
            key = nil
        case #selector(cancelOperation(_:)), #selector(complete(_:)):
            // Esc / ⌥Esc: no word-completion popup in the command box. Esc closes the find
            // bar, or unselects the picked blocks and selected text.
            if selector == #selector(cancelOperation(_:)), let session {
                if session.search.isVisible { session.search.close() } else { session.clearSelections() }
            }
            return
        default:
            key = nil
        }
        if let key, handle(key) { return }
        super.doCommand(by: selector)
    }

    /// Returns false when the key should fall through to normal text editing.
    private func handle(_ key: InputKey) -> Bool {
        guard let session else { return false }
        switch InputKeyDecision.decide(key, boxText: string, atPrompt: session.atPrompt) {
        case let .submit(bytes, recordHistory):
            if !string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { session.noteSubmitted() }
            if recordHistory { AppHistory.record(string, directory: session.currentDirectory) }
            session.send(bytes)
            if recordHistory { session.history.record(string) } else { session.history.resetNavigation() }
            replaceAll(with: "")
        case .clearBox:
            session.history.resetNavigation()
            replaceAll(with: "")
        case let .sendToPTY(bytes):
            if bytes == [12] { session.clearBlocks() }
            session.send(bytes)
        case .insertNewline:
            insertNewlineIgnoringFieldEditor(nil)
        case .historyPrevious:
            if let text = session.history.previous(current: string) { replaceAll(with: text) }
        case .historyNext:
            if let text = session.history.next() { replaceAll(with: text) }
        case .passThrough:
            return false
        case .ignore:
            break
        }
        return true
    }

    private var caretLocation: Int { selectedRange().location }

    private var textBeforeCaret: Substring {
        let s = string as NSString
        return Substring(s.substring(to: min(caretLocation, s.length)))
    }

    private var textAfterCaret: Substring {
        let s = string as NSString
        let end = min(NSMaxRange(selectedRange()), s.length)
        return Substring(s.substring(from: end))
    }

    /// Replaces the box's text (e.g. an alias waiting for its arguments), caret at the end.
    func setCommand(_ text: String) { replaceAll(with: text) }

    private func replaceAll(with text: String) {
        string = text
        setSelectedRange(NSRange(location: (text as NSString).length, length: 0))
        updateSuggestion()
        undoManager?.removeAllActions(withTarget: textStorage as Any)
        onTextChange?()
    }
}
