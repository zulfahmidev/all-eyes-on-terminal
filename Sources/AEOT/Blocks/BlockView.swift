import AppKit
import AEOTCore
import SwiftUI

/// One command block: "dir (duration)", the command in bold, then its output. The ⋮ menu
/// is always shown at the top right, level with the folder line.
struct BlockView: View {
    let session: TerminalSession
    let block: BlockSnapshot
    /// Its header is shown pinned at the top (the filter box opens there instead).
    var isStuck = false
    let palette: TerminalPalette
    let isDark: Bool
    /// Picked with a click (highlighted; the ⋮ menu stays visible).
    var isSelected = false
    /// Find-in-output matches in this block, and the current one.
    var matches: [LogSearch.Match] = []
    var currentMatch: LogSearch.Match?

    // Actions (made here, not passed in, so the view's inputs stay comparable).
    /// A click on the block; true when ⌘ was held (adds it to the picks).
    private var onSelect: (Bool) -> Void {
        { [session, id = block.id] extend in session.select(block: id, extend: extend) }
    }
    /// Text selected in the output (nil: none).
    private var onTextSelection: (BlockTextView, String?) -> Void {
        { [session, id = block.id, command = block.command] view, text in
            session.textSelectionChanged(in: view, blockID: id, command: command, text: text)
        }
    }
    /// ⌘-click on a file path in the output; true when it was opened.
    private var onOpenFile: (FileReference) -> Bool {
        { [directory = block.directory] ref in FileOpener.open(ref, directory: directory) }
    }
    /// "Ask AI…" in the ⋮ menu: the answer goes to the AI panel.
    private var onAskAI: (String) -> Void {
        { [session, block] question in session.askAI(about: block, question: question) }
    }
    /// The active filter's shown line indices (nil: no filter).
    private var filtered: (indices: [Int], key: Int)? {
        guard let result = session.filterResult(for: block) else { return nil }
        return (result.indices, result.key)
    }

    private var filterOpen: Bool { session.openFilterBlockID == block.id && !isStuck }

    private static func stopText(_ reason: StopReason) -> String {
        switch reason {
        case .quit: "Stopped when AEOT quit"
        case .workspaceClosed: "Stopped when the workspace closed"
        case .windowClosed: "Stopped when the window closed"
        }
    }

    var body: some View {
        let filtered = self.filtered
        let lines = filtered.map { $0.indices.map { block.lines[$0] } } ?? block.lines
        let continues = filtered.map { SoftWrap.filtered(block.continues, indices: $0.indices) } ?? block.continues
        VStack(alignment: .leading, spacing: 3) {
            if let command = block.command {
                // ⋮ sits at the top right, level with the folder line, however long the command is.
                HStack(alignment: .top, spacing: 8) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(BlockHeaderText.header(block))
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.secondary)
                        Text(command)
                            .font(.system(size: 13, weight: .bold, design: .monospaced))
                            .textSelection(.enabled)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    HStack(spacing: 0) {
                        BlockFilterButton(session: session, blockID: block.id)
                        menuButton
                    }
                    .padding(.top, -4)
                }
                .padding(.bottom, block.lines.isEmpty ? 0 : 3)
                // The filter box floats under the header, over the output.
                .overlay(alignment: .bottomTrailing) {
                    if filterOpen {
                        // A zero-height anchor at the header's bottom; the box hangs below it.
                        Color.clear.frame(height: 0).overlay(alignment: .topTrailing) {
                            BlockFilterPanel(session: session, block: block)
                                .fixedSize()
                                .padding(.top, 4)
                        }
                    }
                }
                .zIndex(1)
                if block.isAwaitingInput {
                    Label("Waiting for the rest of the command (e.g. a closing quote). Type it below, or press Ctrl+C to cancel.",
                          systemImage: "ellipsis.circle")
                        .font(.system(size: 11))
                        .foregroundStyle(.orange)
                }
                if let stopped = block.stopped {
                    Label(Self.stopText(stopped), systemImage: "stop.circle")
                        .font(.system(size: 11))
                        .foregroundStyle(.orange)
                }
            }
            if block.hiddenLineCount > 0 {
                Text("\u{22EF} \(block.hiddenLineCount) earlier lines not shown")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.tertiary)
            }
            if filtered != nil && lines.isEmpty && !block.lines.isEmpty {
                Text("No lines match the filter")
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
            }
            if !lines.isEmpty {
                let (shownMatches, shownCurrent) = Self.map(matches, currentMatch, through: filtered?.indices)
                BlockOutputView(lines: lines, continues: continues, version: filtered?.key ?? block.version, palette: palette, isDark: isDark,
                                matches: shownMatches, currentMatch: shownCurrent, onClick: onSelect,
                                onTextSelection: onTextSelection, onOpenFile: onOpenFile)
                    .frame(height: CGFloat(lines.count) * BlockOutputView.lineHeight)
                    // Find: a marker on the current match's line, for the list to scroll to.
                    .overlay(alignment: .top) {
                        if let line = shownCurrent?.line {
                            VStack(spacing: 0) {
                                Color.clear.frame(height: CGFloat(line) * BlockOutputView.lineHeight)
                                Color.clear.frame(height: BlockOutputView.lineHeight).id(LogSearchModel.currentLineID)
                                Spacer(minLength: 0)
                            }
                            .allowsHitTesting(false)
                        }
                    }
            }
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(block.isFailed ? Color.red.opacity(isDark ? 0.14 : 0.08) : Color.clear)
        // Selected: a neutral (white / grey) highlight, not the accent colour.
        .background(isSelected ? (isDark ? Color.white.opacity(0.09) : Color.black.opacity(0.06)) : Color.clear)
        .overlay(alignment: .leading) {
            if isSelected || block.isFailed {
                Rectangle()
                    .fill(isSelected ? (isDark ? Color.white.opacity(0.7) : Color.black.opacity(0.45)) : Color.red.opacity(0.85))
                    .frame(width: 3)
            }
        }
        // Clicking the header / command selects the block (output clicks come from the text view).
        .contentShape(Rectangle())
        .onTapGesture { onSelect(NSEvent.modifierFlags.contains(.command)) }
        .overlay(alignment: .bottom) {
            Rectangle().fill(Color.primary.opacity(0.08)).frame(height: 1)
        }
        // Startup output has no command row: the buttons go to the top right.
        .overlay(alignment: .topTrailing) {
            if block.command == nil {
                VStack(alignment: .trailing, spacing: 4) {
                    HStack(spacing: 0) {
                        BlockFilterButton(session: session, blockID: block.id)
                        menuButton
                    }
                    if filterOpen {
                        BlockFilterPanel(session: session, block: block)
                    }
                }
                .padding(.top, 6).padding(.trailing, 16)
            }
        }
    }

    /// Find matches in the shown (filtered) lines.
    private static func map(_ matches: [LogSearch.Match], _ current: LogSearch.Match?,
                            through indices: [Int]?) -> ([LogSearch.Match], LogSearch.Match?) {
        guard let indices else { return (matches, current) }
        var position: [Int: Int] = [:]
        for (shown, original) in indices.enumerated() { position[original] = shown }
        func move(_ m: LogSearch.Match) -> LogSearch.Match? {
            position[m.line].map { LogSearch.Match(line: $0, range: m.range) }
        }
        return (matches.compactMap(move), current.flatMap(move))
    }

    private var menuButton: some View {
        BlockMenuButton(block: block, visible: true, onAskAI: onAskAI, listensForDebug: true)
    }
}

/// Texts shared by a block and its sticky header.
enum BlockHeaderText {
    /// "~/app (1.2s)".
    static func header(_ block: BlockSnapshot) -> String {
        let dir = TabTitle.displayPath(block.directory, home: NSHomeDirectory())
        guard let duration = block.duration else { return dir }
        return "\(dir) (\(DurationFormat.string(duration)))"
    }
}

/// The ⋮ menu of a block: Copy Command, Copy Output, Ask AI…. Kept in the view tree while
/// hidden so its question box can stay open.
struct BlockMenuButton: View {
    let block: BlockSnapshot
    /// Shown (hover / selected); it also stays while its menu or question box is open.
    var visible: Bool
    var onAskAI: ((String) -> Void)?
    /// The block itself (not its sticky header) answers the debug "ask" notification.
    var listensForDebug = false
    @State private var asking = false
    @State private var menuOpen = false

    var body: some View {
        let shown = visible || asking || menuOpen
        DropdownButton(help: "Copy or ask AI about this block", onOpenChange: { menuOpen = $0 }) {
            VStack(spacing: 2) {
                ForEach(0..<3, id: \.self) { _ in Circle().frame(width: 2.5, height: 2.5) }
            }
            .foregroundStyle(.secondary)
            .frame(width: 26, height: 22)
            .contentShape(Rectangle())
        } menu: { dismiss in
            DropdownMenuList(entries: menuEntries, dismiss: dismiss)
        }
        .popover(isPresented: $asking, arrowEdge: .top) {
            AskBlockPopover { question in
                asking = false
                onAskAI?(question)
            }
        }
        .opacity(shown ? 1 : 0)
        .allowsHitTesting(shown)
        .animation(.easeOut(duration: 0.12), value: shown)
        #if DEBUG
        // Scripted tests open the question box without a mouse.
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("aeot.debug.askBlock"))) { note in
            if listensForDebug, (note.object as? Int) == block.id { asking = true }
        }
        #endif
    }

    private var menuEntries: [DropdownEntry] {
        var entries: [DropdownEntry] = []
        if let command = block.command {
            entries.append(.item("Copy Command", icon: "terminal") { Self.copy(command) })
        }
        // A long line wrapped at the terminal width is copied as one line.
        let output = SoftWrap.join(block.lines.map { $0.map(\.text).joined() }, continues: block.continues)
        entries.append(.item("Copy Output", icon: "doc.on.doc", enabled: !block.lines.isEmpty) { Self.copy(output) })
        if onAskAI != nil {
            entries.append(.separator)
            entries.append(.item("Ask AI\u{2026}", icon: "sparkles") { asking = true })
        }
        return entries
    }

    private static func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}

/// The question box of "Ask AI" on a block. Enter sends; empty means "explain".
private struct AskBlockPopover: View {
    let onSend: (String) -> Void
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        HStack(alignment: .bottom, spacing: 8) {
            TextField("Ask about this block\u{2026} (Enter = explain)", text: $text, axis: .vertical)
                .textFieldStyle(.plain)
                .font(.system(size: 12))
                .lineLimit(1...5)
                .focused($focused)
                .onSubmit(send)
            Button(action: send) { Image(systemName: "arrow.up.circle.fill").font(.system(size: 16)) }
                .buttonStyle(.hoverPlain)
                .foregroundStyle(Color.accentColor)
                .help("Ask (answer in the AI panel)")
        }
        .padding(10)
        .frame(width: 320)
        .onAppear { focused = true }
    }

    private func send() {
        let question = text.trimmingCharacters(in: .whitespacesAndNewlines)
        onSend(question.isEmpty ? "Explain this block." : question)
    }
}
