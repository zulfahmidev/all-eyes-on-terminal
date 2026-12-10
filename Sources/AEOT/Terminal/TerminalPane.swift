import SwiftUI
import AEOTCore

/// Header, terminal output and (in input mode) the floating command box for one tab.
struct TerminalPane: View {
    let session: TerminalSession
    @State private var inputHeight: CGFloat = InputBox.lineHeight
    @Environment(\.colorScheme) private var colorScheme

    private var isDark: Bool { colorScheme == .dark }
    private var isInput: Bool { session.mode == .input }
    /// Only full-screen programs (vim, ssh, REPLs) show the real terminal; a long-running
    /// command keeps streaming into the block list.
    private var showsTerminal: Bool { session.mode == .direct }

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                // The real terminal always keeps its size (it sets the PTY's columns);
                // in input mode it is hidden behind the block list.
                // Hidden only in input mode: while a command runs the (invisible) terminal
                // takes the keystrokes, and a hidden view can't be first responder.
                TerminalViewHost(session: session, hidden: isInput)
                    .padding(.horizontal, 16)
                    // Full-screen programs (claude, vim…) get breathing room at the bottom
                    // edge, matching the input region's padding.
                    .padding(.bottom, showsTerminal ? 14 : 0)
                    .padding(.top, 6)
                    .opacity(showsTerminal ? 1 : 0)
                    .allowsHitTesting(showsTerminal)
                if !showsTerminal {
                    BlockListView(session: session, palette: .forDarkMode(isDark), isDark: isDark)
                        .padding(.bottom, isInput ? 0 : 10)
                        .overlay(alignment: .topTrailing) {
                            if session.search.isVisible {
                                FindBar(session: session, search: session.search)
                                    .padding(.top, 10)
                                    .padding(.trailing, 14)
                                    .transition(.opacity.combined(with: .move(edge: .top)))
                            }
                        }
                        .animation(.easeOut(duration: 0.12), value: session.search.isVisible)
                }
            }
            if session.mode == .running {
                runningBar
            }
            if session.mode == .input {
                inputBox
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            }
        }
        .navigationTitle(session.title)
        .navigationSubtitle(session.displayPath == session.title ? "" : session.displayPath)
        .animation(.easeInOut(duration: 0.15), value: session.mode)
        .onChange(of: session.mode) { session.focusActiveView() }
        .onAppear {
            session.isVisible = true
            session.focusActiveView()
        }
        .onDisappear { session.isVisible = false }
    }

    /// Warp-style input: a context chip row (folder, git branch) above the command line.
    private var inputBox: some View {
        VStack(alignment: .leading, spacing: 8) {
            ChipBar(session: session)
            InputBox(session: session, height: $inputHeight)
                .frame(height: inputHeight)
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .top) {
            Rectangle().fill(Color.primary.opacity(0.1)).frame(height: 1)
        }
    }

    /// Shown while a long-running command has the keyboard: how to stop it.
    private var runningBar: some View {
        HStack(spacing: 8) {
            ProgressView().controlSize(.small)
            Text("Running \u{2014} keystrokes go to the program. Press \u{2303}C to stop.")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            Spacer()
            Button("Stop") { session.send([3]) }
                .controlSize(.small)
                .help("Send \u{2303}C to the running command")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .overlay(alignment: .top) { Rectangle().fill(Color.primary.opacity(0.1)).frame(height: 1) }
    }
}
