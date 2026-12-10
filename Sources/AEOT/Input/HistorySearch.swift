import AEOTCore
import SwiftUI

/// Ctrl+R: search past commands (this folder first, then other folders). ↑↓ move, Enter
/// puts the command in the input box (it doesn't run), Esc closes.
struct HistorySearchView: View {
    let history: CommandHistory
    let directory: String
    let initialQuery: String
    let onPick: (String) -> Void
    @State private var query = ""
    @State private var highlighted: String?
    @FocusState private var focused: Bool

    private static let rowHeight: CGFloat = 26
    private static let maxListHeight: CGFloat = 320

    private var results: (here: [HistoryItem], elsewhere: [HistoryItem]) {
        history.search(query, directory: directory)
    }

    var body: some View {
        let r = results
        let all = r.here + r.elsewhere
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").font(.system(size: 11)).foregroundStyle(.secondary)
                TextField("Search history", text: $query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12, design: .monospaced))
                    .focused($focused)
                    .focusEffectDisabled()
                    .onSubmit { if let h = highlighted ?? all.first?.command { onPick(h) } }
                    .onKeyPress(.downArrow) { move(1, in: all); return .handled }
                    .onKeyPress(.upArrow) { move(-1, in: all); return .handled }
                    .onChange(of: query) { highlighted = all.first?.command }
                Text("\u{21A9} insert").font(.system(size: 10)).foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 12)
            .frame(height: 34)
            Rectangle().fill(Color.primary.opacity(0.1)).frame(height: 1)
            if all.isEmpty {
                Text(query.isEmpty ? "No commands yet" : "No matches")
                    .font(.system(size: 12)).foregroundStyle(.secondary).padding(12)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            if !r.here.isEmpty {
                                header("IN THIS FOLDER")
                                ForEach(r.here, id: \.command) { row($0) }
                            }
                            if !r.elsewhere.isEmpty {
                                header("OTHER FOLDERS")
                                ForEach(r.elsewhere, id: \.command) { row($0) }
                            }
                        }
                        .padding(5)
                    }
                    .frame(height: min(CGFloat(all.count + 2) * Self.rowHeight + 10, Self.maxListHeight))
                    .onChange(of: highlighted) { if let h = highlighted { proxy.scrollTo(h) } }
                }
            }
        }
        .frame(width: 520)
        .onAppear {
            query = initialQuery
            focused = true
            highlighted = results.here.first?.command ?? results.elsewhere.first?.command
        }
    }

    private func header(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 9, weight: .semibold))
            .foregroundStyle(.tertiary)
            .padding(.horizontal, 8)
            .padding(.top, 6).padding(.bottom, 2)
    }

    private func row(_ item: HistoryItem) -> some View {
        let isHighlighted = highlighted == item.command
        return Button { onPick(item.command) } label: {
            HStack(spacing: 10) {
                Text(item.command)
                    .font(.system(size: 12, design: .monospaced))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 8)
                Text(item.directory.map { ($0 as NSString).lastPathComponent } ?? "\(item.count)\u{00D7}")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 8)
            .frame(height: Self.rowHeight)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.primary.opacity(isHighlighted ? 0.12 : 0)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.hoverPlainNoHighlight)
        .onHover { if $0 { highlighted = item.command } }
        .id(item.command)
    }

    private func move(_ step: Int, in all: [HistoryItem]) {
        guard !all.isEmpty else { return }
        let i = all.firstIndex { $0.command == highlighted } ?? (step > 0 ? -1 : all.count)
        highlighted = all[(i + step + all.count) % all.count].command
    }
}

extension TerminalSession {
    /// Ctrl+R in the input box: the history search, above the box.
    func openHistorySearch() {
        guard mode == .input else { return }
        let box = inputTextView
        let view = HistorySearchView(history: AppHistory.history, directory: currentDirectory ?? NSHomeDirectory(),
                                     initialQuery: box.string.trimmingCharacters(in: .whitespacesAndNewlines),
                                     onPick: { [weak self] command in
                                         DropdownController.shared.close()
                                         guard let self else { return }
                                         self.inputTextView.setCommand(command)
                                         self.inputTextView.window?.makeFirstResponder(self.inputTextView)
                                     })
        _ = DropdownController.shared.toggle(from: box, content: AnyView(DropdownChrome { view }), onClose: {})
    }
}
