import AppKit
import AEOTCore
import SwiftUI

/// Read-only, selectable text for a block's output. Lines are pre-wrapped at the
/// terminal width, so the text view never wraps.
struct BlockOutputView: NSViewRepresentable {
    let lines: [StyledLine]
    /// Per line: it continues the line before it (copied without the line break).
    var continues: [Bool] = []
    let version: Int
    let palette: TerminalPalette
    let isDark: Bool
    /// Find-in-output matches in this block, and the current one (highlighted stronger).
    var matches: [LogSearch.Match] = []
    var currentMatch: LogSearch.Match?
    /// A click that didn't select text (selects the block; true with ⌘).
    var onClick: ((Bool) -> Void)?
    /// The text selection changed (nil: nothing selected).
    var onTextSelection: ((BlockTextView, String?) -> Void)?
    /// ⌘-click on a file path; true when it was opened.
    var onOpenFile: ((FileReference) -> Bool)?

    static let lineHeight: CGFloat = ceil(NSLayoutManager().defaultLineHeight(for: StyledText.font))
    /// How many dropped top lines are handled incrementally (more: rebuilt).
    static let maxShift = 400

    final class Coordinator: NSObject, NSTextViewDelegate {
        var onTextSelection: ((BlockTextView, String?) -> Void)?
        var renderedVersion = -1
        var renderedDark: Bool?
        /// What the text view shows, to update only the lines that changed.
        var renderedLines: [StyledLine] = []
        var lineLengths: [Int] = []
        var shownMatches: [LogSearch.Match] = []
        var shownCurrent: LogSearch.Match?

        func textViewDidChangeSelection(_ notification: Notification) {
            guard let tv = notification.object as? BlockTextView else { return }
            let text = tv.selectedRange().length > 0 ? tv.selectedText : nil
            let report = onTextSelection
            // Not during a SwiftUI update (a re-render can reset the selection).
            DispatchQueue.main.async { report?(tv, text) }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> BlockTextView {
        let tv = BlockTextView()
        tv.isEditable = false
        tv.isSelectable = true
        tv.drawsBackground = false
        tv.isRichText = true
        tv.textContainerInset = .zero
        tv.textContainer?.lineFragmentPadding = 0
        tv.textContainer?.widthTracksTextView = false
        tv.textContainer?.containerSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        tv.isHorizontallyResizable = false
        tv.isVerticallyResizable = false
        tv.selectedTextAttributes = [.backgroundColor: NSColor.controlAccentColor.withAlphaComponent(0.35)]
        tv.delegate = context.coordinator
        // Contiguous layout: with non-contiguous layout a block at its line cap (lines dropped
        // at the top, new ones added at the bottom, same frame) kept stale line positions and
        // showed empty space or old lines while a server kept logging, even when redrawn.
        tv.layoutManager?.allowsNonContiguousLayout = false
        // The block's frame is lines × lineHeight: every line must be exactly that tall.
        tv.layoutManager?.delegate = FixedLineHeight.shared
        return tv
    }

    func updateNSView(_ tv: BlockTextView, context: Context) {
        tv.onClick = onClick
        tv.onOpenFile = onOpenFile
        let c = context.coordinator
        c.onTextSelection = onTextSelection
        defer { applyHighlights(tv, c) }
        guard c.renderedVersion != version || c.renderedDark != isDark else { return }
        let themeChanged = c.renderedDark != isDark
        c.renderedVersion = version
        c.renderedDark = isDark
        guard let storage = tv.textStorage else { return }
        // Streaming output mostly appends or rewrites the last lines: replace from the
        // first changed line on instead of re-laying out the whole block.
        var k = 0
        if !themeChanged {
            // A block at the line cap drops lines at the top as new ones arrive: remove just
            // those, keep the unchanged lines after them, replace the rest (LineUpdatePlan).
            let plan = LineUpdatePlan.make(old: c.renderedLines, new: lines, maxShift: Self.maxShift)
            let d = plan.dropped
            if d > 0 {
                let removed = c.lineLengths[0..<d].reduce(0, +) + d
                storage.deleteCharacters(in: NSRange(location: 0, length: removed))
                c.renderedLines.removeFirst(d)
                c.lineLengths.removeFirst(d)
            }
            k = plan.kept
        }
        if k == 0 {
            storage.setAttributedString(StyledText.attributedString(lines, palette: palette))
        } else if k < lines.count || k < c.renderedLines.count {
            // Start of line k, including the newline before it.
            let start = c.lineLengths[0..<k].reduce(0, +) + (k - 1)
            let tail = NSMutableAttributedString()
            if k < lines.count {
                tail.append(NSAttributedString(string: "\n", attributes: [.font: StyledText.font]))
                tail.append(StyledText.attributedString(lines[k...], palette: palette))
            }
            storage.replaceCharacters(in: NSRange(location: start, length: storage.length - start), with: tail)
        }
        c.renderedLines = lines
        c.lineLengths = lines.map(StyledText.length(of:))
        tv.softBreaks = SoftWrap.softBreaks(lineLengths: c.lineLengths, continues: continues)
        #if DEBUG
        tv.debugDrawn = .zero
        #endif
        c.shownMatches = []  // the text changed: redraw the highlights
        c.shownCurrent = nil
    }

    /// Find matches as temporary background colours (they don't touch the text itself).
    private func applyHighlights(_ tv: BlockTextView, _ c: Coordinator) {
        guard let layout = tv.layoutManager, let storage = tv.textStorage else { return }
        guard c.shownMatches != matches || c.shownCurrent != currentMatch || !matches.isEmpty && c.shownMatches.isEmpty else { return }
        layout.removeTemporaryAttribute(.backgroundColor, forCharacterRange: NSRange(location: 0, length: storage.length))
        var starts: [Int] = []
        var offset = 0
        for length in c.lineLengths { starts.append(offset); offset += length + 1 }
        for m in matches where m.line < starts.count {
            let range = NSRange(location: starts[m.line] + m.range.location, length: m.range.length)
            guard NSMaxRange(range) <= storage.length else { continue }
            let color = m == currentMatch ? NSColor.systemOrange.withAlphaComponent(0.75) : NSColor.systemYellow.withAlphaComponent(0.35)
            layout.addTemporaryAttribute(.backgroundColor, value: color, forCharacterRange: range)
        }
        c.shownMatches = matches
        c.shownCurrent = currentMatch
    }
}

/// Lays every line out exactly `BlockOutputView.lineHeight` tall with one baseline.
/// Glyphs from fallback fonts (Thai, Arabic, Devanagari, Braille spinners…) would make
/// their lines taller or shorter, so the text would overflow the block's frame into the
/// next block or leave blank space under it.
final class FixedLineHeight: NSObject, NSLayoutManagerDelegate {
    /// The layout manager holds its delegate weakly.
    static let shared = FixedLineHeight()
    private let baseline = NSLayoutManager().defaultBaselineOffset(for: StyledText.font)

    func layoutManager(_ layoutManager: NSLayoutManager,
                       shouldSetLineFragmentRect lineFragmentRect: UnsafeMutablePointer<NSRect>,
                       lineFragmentUsedRect: UnsafeMutablePointer<NSRect>,
                       baselineOffset: UnsafeMutablePointer<CGFloat>,
                       in textContainer: NSTextContainer, forGlyphRange glyphRange: NSRange) -> Bool {
        lineFragmentRect.pointee.size.height = BlockOutputView.lineHeight
        lineFragmentUsedRect.pointee.size.height = BlockOutputView.lineHeight
        baselineOffset.pointee = baseline
        return true
    }
}

/// Text selected in one block's output.
struct BlockTextSelection: Equatable {
    var blockID: Int
    var command: String?
    var text: String
    /// Counted once (the AI chip shows it on every redraw).
    let lineCount: Int

    init(blockID: Int, command: String?, text: String) {
        self.blockID = blockID
        self.command = command
        self.text = text
        lineCount = text.reduce(1) { $1 == "\n" ? $0 + 1 : $0 }
    }
}

/// Marker class so key forwarding and focus logic can recognise block text.
final class BlockTextView: NSTextView {
    override var acceptsFirstResponder: Bool { true }
    #if DEBUG
    /// What has been drawn since the text last changed (driver `drawcheck`).
    var debugDrawn = NSRect.zero
    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        debugDrawn = debugDrawn.union(dirtyRect)
    }
    #endif
    /// Newlines in the text that only mark where a long line was wrapped (`SoftWrap`).
    var softBreaks = IndexSet()
    /// A click that didn't select text; true when ⌘ was held (adds the block to the picks).
    var onClick: ((Bool) -> Void)?
    /// ⌘-click on a file path; true when it was opened.
    var onOpenFile: ((FileReference) -> Bool)?

    override func mouseDown(with event: NSEvent) {
        // ⌘-click on a web link opens it in the browser, on "src/x.js:12:3" opens the file
        // (otherwise ⌘-click adds the block to the picks).
        if event.modifierFlags.contains(.command), event.clickCount == 1 {
            let point = convert(event.locationInWindow, from: nil)
            if let url = webLink(at: point), SafeLinks.canOpen(url) {
                #if DEBUG
                if DebugDriver.isRunning { print("[driver] open link \(url.absoluteString)"); return }
                #endif
                NSWorkspace.shared.open(url)
                return
            }
            if let ref = fileReference(at: point), onOpenFile?(ref) == true { return }
        }
        super.mouseDown(with: event)  // tracks a drag selection until the mouse is up
        if selectedRange().length == 0 {
            onClick?(event.modifierFlags.contains(.command))
        } else if window?.firstResponder !== self {
            // Selected text takes the keyboard focus so ⌘C copies it.
            window?.makeFirstResponder(self)
        }
    }

    /// The http(s) link under a point of the text.
    func webLink(at point: NSPoint) -> URL? {
        guard let (line, offset) = lineAndOffset(at: point) else { return nil }
        return FileReference.webLink(in: line, at: offset)
    }

    /// The file reference under a point of the text (only over actual characters).
    func fileReference(at point: NSPoint) -> FileReference? {
        guard let (line, offset) = lineAndOffset(at: point) else { return nil }
        return FileReference.find(in: line, at: offset)
    }

    /// The line under a point (only over actual characters) and the UTF-16 offset in it.
    private func lineAndOffset(at point: NSPoint) -> (String, Int)? {
        guard let layout = layoutManager, let container = textContainer, layout.numberOfGlyphs > 0 else { return nil }
        let glyph = layout.glyphIndex(for: point, in: container, fractionOfDistanceThroughGlyph: nil)
        guard layout.boundingRect(forGlyphRange: NSRange(location: glyph, length: 1), in: container).contains(point) else { return nil }
        let index = layout.characterIndexForGlyph(at: glyph)
        let ns = string as NSString
        guard index < ns.length else { return nil }
        let lineRange = ns.lineRange(for: NSRange(location: index, length: 0))
        let line = ns.substring(with: lineRange).trimmingCharacters(in: .newlines)
        return (line, index - lineRange.location)
    }

    /// The selected text (several ranges are joined by newlines), with lines wrapped at the
    /// terminal width joined back as the program printed them.
    var selectedText: String {
        // The storage's own string: no copy of the whole block per drag event.
        let ns = (textStorage?.string ?? "") as NSString
        return SoftWrap.text(ns, ranges: selectedRanges.map(\.rangeValue), softBreaks: softBreaks)
    }

    /// ⌘C: plain text without the wrap line breaks (pasted JSON stays one line).
    override func copy(_ sender: Any?) {
        let text = selectedText
        guard !text.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}
