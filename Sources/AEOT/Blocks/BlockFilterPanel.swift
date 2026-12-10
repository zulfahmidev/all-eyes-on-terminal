import AppKit
import AEOTCore
import SwiftUI

/// The filter button next to a block's ⋮: opens the floating filter box of that block.
/// Highlighted while a filter is active.
struct BlockFilterButton: View {
    let session: TerminalSession
    let blockID: Int

    var body: some View {
        let active = session.blockFilters[blockID]?.isActive == true
        let open = session.openFilterBlockID == blockID
        Button {
            session.openFilterBlockID = open ? nil : blockID
        } label: {
            Image(systemName: active ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(active || open ? Color.primary : .secondary)
                .frame(width: 26, height: 22)
                .contentShape(Rectangle())
        }
        .buttonStyle(.hoverPlain)
        .help(active ? "Filter: \u{201C}\(session.blockFilters[blockID]?.query ?? "")\u{201D}" : "Filter this block\u{2019}s output")
    }
}

/// Floating filter box of one block (like Warp's): query, clear, regex / case / invert,
/// and how many lines are shown.
struct BlockFilterPanel: View {
    let session: TerminalSession
    let block: BlockSnapshot
    @FocusState private var focused: Bool

    private var blockID: Int { block.id }

    private var filter: Binding<LineFilter> {
        Binding(get: { session.blockFilters[blockID] ?? LineFilter() },
                set: { session.blockFilters[blockID] = $0 })
    }

    var body: some View {
        let result = session.filterResult(for: block)
        HStack(spacing: 6) {
            HStack(spacing: 4) {
                TextField("Filter block output", text: filter.query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .focused($focused)
                    .onExitCommand(perform: close)
                if !filter.wrappedValue.query.isEmpty {
                    Button { filter.wrappedValue.query = "" } label: {
                        Image(systemName: "xmark.circle").font(.system(size: 11)).frame(width: 20, height: 22).contentShape(Rectangle())
                    }
                    .buttonStyle(.hoverPlain)
                    .foregroundStyle(.secondary)
                    .help("Clear the filter")
                }
            }
            .padding(.horizontal, 8)
            .frame(width: 220, height: 26)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.primary.opacity(0.07)))
            toggle(".*", isOn: filter.regex, help: "Regular expression")
            toggle("Aa", isOn: filter.caseSensitive, help: "Match case")
            toggle(nil, systemImage: "arrow.left.arrow.right", isOn: filter.invert, help: "Invert: show the lines that don\u{2019}t match")
            Divider().frame(height: 16)
            Label(result?.error == nil ? "\(result?.indices.count ?? block.lines.count)" : "Error",
                  systemImage: "line.3.horizontal")
                .font(.system(size: 11).monospacedDigit())
                .foregroundStyle(result?.error == nil ? Color.secondary : Color.red)
                .help(result?.error ?? "Lines shown")
                .frame(minWidth: 44, alignment: .leading)
        }
        .padding(6)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(.regularMaterial))
        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Color.primary.opacity(0.1)))
        .shadow(color: .black.opacity(0.25), radius: 10, y: 4)
        .onAppear { focused = true }
    }

    private func close() {
        session.openFilterBlockID = nil
        session.focusActiveView()
    }

    private func toggle(_ label: String?, systemImage: String? = nil, isOn: Binding<Bool>, help: String) -> some View {
        Button { isOn.wrappedValue.toggle() } label: {
            Group {
                if let label { Text(label).font(.system(size: 11, weight: .semibold, design: .monospaced)) }
                if let systemImage { Image(systemName: systemImage).font(.system(size: 11)) }
            }
            // On: neutral (white / grey), like AEOT's other selections.
            .foregroundStyle(isOn.wrappedValue ? Color.primary : .secondary)
            .frame(width: 24, height: 22)
            .background(RoundedRectangle(cornerRadius: 4).fill(isOn.wrappedValue ? Color.primary.opacity(0.16) : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.hoverPlain)
        .help(help)
    }
}
