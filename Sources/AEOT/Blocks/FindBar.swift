import AppKit
import AEOTCore
import SwiftUI

/// ⌘F bar floating at the top right of the terminal (like Warp's): query, regex / case /
/// selected-block toggles, match count, previous / next, close.
struct FindBar: View {
    let session: TerminalSession
    @Bindable var search: LogSearchModel
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 6) {
            HStack(spacing: 4) {
                TextField("Find", text: $search.query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .focused($focused)
                    .onSubmit {
                        if NSEvent.modifierFlags.contains(.shift) { search.previous() } else { search.next() }
                        focused = true
                    }
                    .onExitCommand(perform: close)
                toggle(".*", isOn: $search.regex, help: "Regular expression")
                toggle("Aa", isOn: $search.caseSensitive, help: "Match case")
                toggle(nil, systemImage: "square.dashed", isOn: $search.selectedOnly, help: "Only the selected blocks")
                    .disabled(session.selectedBlockIDs.isEmpty)
            }
            .padding(.horizontal, 8)
            .frame(width: 280, height: 26)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.primary.opacity(0.07)))
            Text(countText)
                .font(.system(size: 11).monospacedDigit())
                .foregroundStyle(search.error == nil ? Color.secondary : Color.red)
                .frame(minWidth: 40)
                .help(search.error ?? "")
            iconButton("arrow.down", help: "Next match (\u{21A9})") { search.next() }
            iconButton("arrow.up", help: "Previous match (\u{21E7}\u{21A9})") { search.previous() }
            iconButton("xmark", help: "Close (Esc)", action: close)
        }
        .padding(6)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(.regularMaterial))
        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Color.primary.opacity(0.1)))
        .shadow(color: .black.opacity(0.25), radius: 10, y: 4)
        .onAppear { focused = true; refresh() }
        .onChange(of: search.focusRequest) { focused = true }
        .onChange(of: search.query) { refresh() }
        .onChange(of: search.regex) { refresh() }
        .onChange(of: search.caseSensitive) { refresh() }
        .onChange(of: search.selectedOnly) { refresh() }
        .onChange(of: session.selectedBlockIDs) { if search.selectedOnly { refresh() } }
    }

    private var countText: String {
        if search.error != nil { return "Error" }
        return search.hits.isEmpty ? "0/0" : "\(search.current + 1)/\(search.hits.count)"
    }

    private func refresh() {
        search.update(blocks: session.blocks, selected: session.selectedBlockIDs)
    }

    private func close() {
        search.close()
        session.focusActiveView()
    }

    private func toggle(_ label: String?, systemImage: String? = nil, isOn: Binding<Bool>, help: String) -> some View {
        Button { isOn.wrappedValue.toggle() } label: {
            Group {
                if let label { Text(label).font(.system(size: 11, weight: .semibold, design: .monospaced)) }
                if let systemImage { Image(systemName: systemImage).font(.system(size: 11)) }
            }
            .foregroundStyle(isOn.wrappedValue ? Color.accentColor : .secondary)
            .frame(width: 24, height: 22)
            .background(RoundedRectangle(cornerRadius: 4).fill(isOn.wrappedValue ? Color.accentColor.opacity(0.18) : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.hoverPlain)
        .help(help)
    }

    private func iconButton(_ symbol: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 11, weight: .medium)).frame(width: 26, height: 26).contentShape(Rectangle())
        }
        .buttonStyle(.hoverPlain)
        .foregroundStyle(.secondary)
        .help(help)
    }
}
