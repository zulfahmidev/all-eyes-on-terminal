import AppKit
import SwiftUI

/// The blocks of a tab, stacked from the bottom up and kept scrolled to the newest.
/// Scrolled up, or with text selected, the list holds still: new output doesn't move it.
/// While scrolled up (or with new output held back) a button jumps back to the bottom.
struct BlockListView: View {
    let session: TerminalSession
    let palette: TerminalPalette
    let isDark: Bool
    /// Whether the list is scrolled to the bottom (follows new output).
    @State private var pinned = true
    /// The blocks shown while the list holds still.
    @State private var frozen: [BlockSnapshot]?
    @State private var hasNewOutput = false
    /// Where each command block is in the visible area (for the sticky header).
    @State private var sticky = StickyHeaderModel()

    private var shown: [BlockSnapshot] {
        (frozen ?? session.blocks).filter { $0.command != nil || !$0.lines.isEmpty }
    }

    var body: some View {
        GeometryReader { geo in
            ScrollViewReader { proxy in
                ScrollView(.vertical) {
                    VStack(alignment: .leading, spacing: 0) {
                        Spacer(minLength: 0)
                        ForEach(shown) { block in
                            // Only plain values (no closures): SwiftUI skips blocks that didn't change.
                            BlockView(session: session, block: block, isStuck: sticky.stuckID == block.id,
                                      palette: palette, isDark: isDark,
                                      isSelected: session.selectedBlockIDs.contains(block.id),
                                      matches: session.search.matches(in: block.id),
                                      currentMatch: session.search.currentHit?.blockID == block.id ? session.search.currentHit?.match : nil)
                                .id(block.id)
                                // An open filter box floats over the blocks below.
                                .zIndex(session.openFilterBlockID == block.id ? 1 : 0)
                                .background {
                                    if block.command != nil {
                                        GeometryReader { g in
                                            Color.clear.preference(key: BlockFramesKey.self,
                                                                   value: [block.id: g.frame(in: .named(Self.space))])
                                        }
                                    }
                                }
                            // Saved output from before ends here.
                            if block.id == session.lastRestoredBlockID, let date = session.restoredAt {
                                RestoredDivider(date: date)
                            }
                        }
                        Color.clear.frame(height: 1).id(Self.bottomID)
                    }
                    // Room above the first block inside the scrolled content, so the pinned
                    // header sits flush under the top bar.
                    .padding(.top, 6)
                    .frame(minHeight: geo.size.height, alignment: .bottom)
                    .background(ScrollPinObserver(follows: pinned && frozen == nil) { pinned = $0 })
                }
                .defaultScrollAnchor(.bottom)
                .coordinateSpace(name: Self.space)
                .onPreferenceChange(BlockFramesKey.self) { [sticky] frames in
                    MainActor.assumeIsolated {
                        // Only what the sticky header needs, assigned only when it changes.
                        let stuck = frames.first { $0.value.minY < -0.5 && $0.value.maxY > 0 }
                        if sticky.stuckID != stuck?.key { sticky.stuckID = stuck?.key }
                        let maxY = stuck?.value.maxY
                        if sticky.stuckMaxY != maxY { sticky.stuckMaxY = maxY }
                    }
                }
                // The command row of the block at the top stays visible while its output scrolls.
                .overlay(alignment: .top) {
                    StickyBlockHeader(session: session, model: sticky, blocks: shown, isDark: isDark,
                                      onAskAI: { [weak session] block, question in session?.askAI(about: block, question: question) },
                                      onTap: { id in
                                          // Show the block's top; stop following new output.
                                          pinned = false
                                          withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo(id, anchor: .top) }
                                      })
                }
                .overlay(alignment: .bottom) {
                    if hasNewOutput || !pinned {
                        Button { jumpToBottom(proxy) } label: {
                            Label(hasNewOutput ? "New output" : "Scroll to bottom", systemImage: "arrow.down")
                                .font(.system(size: 11, weight: .medium))
                                .padding(.horizontal, 10).padding(.vertical, 5)
                                .background(Capsule().fill(.regularMaterial))
                                .overlay(Capsule().strokeBorder(Color.primary.opacity(0.12)))
                                .shadow(color: .black.opacity(0.2), radius: 6, y: 2)
                        }
                        .buttonStyle(.hoverPlain)
                        .help("Jump to the newest output")
                        .padding(.bottom, 10)
                        .transition(.opacity)
                    }
                }
                .animation(.easeOut(duration: 0.12), value: hasNewOutput || !pinned)
                // The sticky header slides up when the next block pushes it out: never over
                // the terminal header above the list.
                .clipped()
                .onChange(of: session.blocksVersion) {
                    if frozen != nil {
                        hasNewOutput = frozen != session.blocks
                        return
                    }
                    if !pinned || session.hasTextSelection {
                        updateFreeze(proxy)
                        return
                    }
                    if session.search.isVisible {
                        session.search.update(blocks: session.blocks, selected: session.selectedBlockIDs)
                    } else {
                        proxy.scrollTo(Self.bottomID, anchor: .bottom)
                    }
                }
                .onChange(of: pinned) { updateFreeze(proxy) }
                .onChange(of: session.hasTextSelection) { updateFreeze(proxy) }
                // A command was sent from the input box: show its output.
                .onChange(of: session.scrollToBottomRequest) { jumpToBottom(proxy) }
                #if DEBUG
                // Scripted tests press "Scroll to bottom" without a mouse.
                .onReceive(NotificationCenter.default.publisher(for: Notification.Name("aeot.debug.jumpBottom"))) { _ in
                    jumpToBottom(proxy)
                }
                #endif
                // Find: show the current match's block.
                .onChange(of: session.search.currentHit) {
                    guard session.search.currentHit != nil else { return }
                    // After the marker has moved to the new match's line.
                    DispatchQueue.main.async {
                        withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo(LogSearchModel.currentLineID, anchor: .center) }
                    }
                }
            }
        }
    }

    /// Holds the list still while scrolled up or while text is selected (re-rendering a
    /// growing block would move the text and drop the selection).
    private func updateFreeze(_ proxy: ScrollViewProxy) {
        let hold = !pinned || session.hasTextSelection
        if hold, frozen == nil {
            frozen = session.blocks
            hasNewOutput = false
        } else if !hold, frozen != nil {
            frozen = nil
            hasNewOutput = false
            DispatchQueue.main.async { proxy.scrollTo(Self.bottomID, anchor: .bottom) }
        }
    }

    private func jumpToBottom(_ proxy: ScrollViewProxy) {
        session.clearTextSelection()
        frozen = nil
        hasNewOutput = false
        pinned = true
        DispatchQueue.main.async { proxy.scrollTo(Self.bottomID, anchor: .bottom) }
    }

    private static let bottomID = "aeot-bottom"
    static let space = "aeot-block-list"
}

/// Frames of the command blocks in the list's visible area.
private struct BlockFramesKey: PreferenceKey {
    static let defaultValue: [Int: CGRect] = [:]
    static func reduce(value: inout [Int: CGRect], nextValue: () -> [Int: CGRect]) {
        value.merge(nextValue()) { $1 }
    }
}

/// Kept outside the list's state so scrolling only redraws the sticky header.
@MainActor
@Observable
final class StickyHeaderModel {
    /// The block whose header is pinned at the top, and where that block ends.
    var stuckID: Int?
    var stuckMaxY: CGFloat?
}

/// The header (folder, command, ⋮) of the block whose top has scrolled out of view, pinned
/// to the top of the list. The next block's header pushes it out as it arrives.
private struct StickyBlockHeader: View {
    let session: TerminalSession
    let model: StickyHeaderModel
    let blocks: [BlockSnapshot]
    let isDark: Bool
    let onAskAI: (BlockSnapshot, String) -> Void
    let onTap: (Int) -> Void
    @State private var height: CGFloat = 46

    var body: some View {
        if let (block, offset) = current, let command = block.command {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(BlockHeaderText.header(block))
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    // One line: a long or multi-line command is cut with "…".
                    Text(Self.oneLine(command))
                        .font(.system(size: 13, weight: .bold, design: .monospaced))
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                HStack(spacing: 0) {
                    BlockFilterButton(session: session, blockID: block.id)
                    BlockMenuButton(block: block, visible: true, onAskAI: { onAskAI(block, $0) })
                }
                .padding(.top, -4)
            }
            .padding(.vertical, 8)
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, alignment: .leading)
            // Frosted: a light tint of the theme colour over a blur of the output scrolling
            // underneath (see-through, not solid).
            .background {
                ZStack {
                    Rectangle().fill(.ultraThinMaterial)
                    Color(nsColor: NSColor(hex: AppSettings.shared.backgroundHex(isDark: isDark)))
                        .opacity(0.3 * max(1 - AppSettings.shared.transparency, 0.5))
                }
            }
            .background(block.isFailed ? Color.red.opacity(isDark ? 0.14 : 0.08) : Color.clear)
            .overlay(alignment: .bottom) { Rectangle().fill(Color.primary.opacity(0.12)).frame(height: 1) }
            .shadow(color: .black.opacity(isDark ? 0.35 : 0.12), radius: 4, y: 2)
            .contentShape(Rectangle())
            .onTapGesture { onTap(block.id) }
            .pointerOnHover()
            .help("Scroll to the start of this block")
            .background(GeometryReader { g in
                Color.clear.onAppear { height = g.size.height }.onChange(of: g.size.height) { height = g.size.height }
            })
            // The block's filter box opens under the pinned header.
            .overlay(alignment: .bottomTrailing) {
                if session.openFilterBlockID == block.id {
                    Color.clear.frame(height: 0).overlay(alignment: .topTrailing) {
                        BlockFilterPanel(session: session, block: block)
                            .fixedSize()
                            .padding(.top, 4)
                            .padding(.trailing, 16)
                    }
                }
            }
            .offset(y: offset)
        }
    }

    static func oneLine(_ command: String) -> String {
        command.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: " ")
    }

    /// The block straddling the top edge, and how far its header is pushed up by the end of
    /// the block (so the next header takes its place).
    private var current: (BlockSnapshot, CGFloat)? {
        guard let id = model.stuckID, let maxY = model.stuckMaxY,
              let block = blocks.first(where: { $0.id == id }) else { return nil }
        let offset = min(0, maxY - height)
        return offset > -height ? (block, offset) : nil
    }
}

/// Reports whether the enclosing scroll view is at (or near) the bottom. Only the user's
/// scrolling (wheel, trackpad, scroller) changes it; the list scrolling itself to follow
/// new output doesn't.
/// While the list follows new output it also stays at the bottom when its visible area
/// changes size (the input box coming back as a command ends, animated): scrolling from
/// SwiftUI then measured the old size and left the last lines under the edge.
private struct ScrollPinObserver: NSViewRepresentable {
    let follows: Bool
    let onChange: (Bool) -> Void

    func makeNSView(context: Context) -> PinView {
        let view = PinView()
        view.onChange = onChange
        view.follows = follows
        return view
    }

    func updateNSView(_ view: PinView, context: Context) {
        view.onChange = onChange
        view.follows = follows
    }

    static func dismantleNSView(_ view: PinView, coordinator: ()) {
        view.stop()
    }

    final class PinView: NSView {
        var onChange: ((Bool) -> Void)?
        var follows = true
        private var monitor: Any?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stop()
            guard window != nil else { return }
            // Dragging the scroller or a trackpad scroll ("live scroll", user-only).
            if let scroll = enclosingScrollView {
                for name in [NSScrollView.didLiveScrollNotification, NSScrollView.didEndLiveScrollNotification] {
                    NotificationCenter.default.addObserver(self, selector: #selector(report), name: name, object: scroll)
                }
                scroll.contentView.postsFrameChangedNotifications = true
                NotificationCenter.default.addObserver(self, selector: #selector(visibleAreaResized),
                                                       name: NSView.frameDidChangeNotification, object: scroll.contentView)
            }
            monitor = NSEvent.addLocalMonitorForEvents(matching: [.scrollWheel, .leftMouseDown, .leftMouseDragged, .leftMouseUp]) { [weak self] event in
                // Wheel / trackpad over the list, or dragging its scroller. Clicks (e.g. on
                // "Scroll to bottom" itself) don't count: they'd measure before the jump.
                if let self, let scroll = self.enclosingScrollView, event.window === self.window,
                   event.type == .scrollWheel
                    ? scroll.bounds.contains(scroll.convert(event.locationInWindow, from: nil))
                    : scroll.verticalScroller.map { $0.bounds.contains($0.convert(event.locationInWindow, from: nil)) } ?? false {
                    // After the scroll view has handled the event.
                    DispatchQueue.main.async { self.report() }
                }
                return event
            }
            #if DEBUG
            NotificationCenter.default.addObserver(self, selector: #selector(report), name: Notification.Name("aeot.debug.userScrolled"), object: nil)
            #endif
        }

        func stop() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
            NotificationCenter.default.removeObserver(self)
        }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        @objc private func visibleAreaResized() {
            guard follows, let scroll = enclosingScrollView, let doc = scroll.documentView else { return }
            let clip = scroll.contentView
            let bottom = doc.isFlipped ? max(0, doc.frame.height - clip.bounds.height) : 0
            guard abs(clip.bounds.minY - bottom) > 0.5 else { return }
            clip.scroll(to: NSPoint(x: clip.bounds.minX, y: bottom))
            scroll.reflectScrolledClipView(clip)
        }

        @objc private func report() {
            guard let scroll = enclosingScrollView, let doc = scroll.documentView else { return }
            let visible = scroll.contentView.bounds
            let distance = doc.isFlipped ? doc.frame.height - visible.maxY : visible.minY
            onChange?(distance <= 24)
        }
    }
}

/// The line between output restored from disk and this session's blocks.
struct RestoredDivider: View {
    let date: Date

    private static let format: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "EEE d MMM, HH:mm"
        return f
    }()

    var body: some View {
        HStack(spacing: 8) {
            Rectangle().fill(Color.primary.opacity(0.12)).frame(height: 1)
            Text("Restored \u{00B7} \(Self.format.string(from: date))")
                .font(.system(size: 11))
                .foregroundStyle(.tertiary)
                .fixedSize()
            Rectangle().fill(Color.primary.opacity(0.12)).frame(height: 1)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
    }
}
