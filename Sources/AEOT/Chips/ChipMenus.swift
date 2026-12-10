import AppKit
import AEOTCore
import SwiftUI

/// The context chips above the input box: folder, git branch and (with nvm) node version.
/// Each opens a small searchable picker; choices run as ordinary, visible commands.
struct ChipBar: View {
    let session: TerminalSession

    var body: some View {
        HStack(spacing: 6) {
            folderChip
            if let branch = session.branch { branchChip(branch) }
            // With lazily loaded nvm there is no node on PATH yet; the chip still lets you pick one.
            if session.hasNvm, session.isNodeProject { nodeChip(session.nodeVersion ?? "not loaded") }
        }
        .disabled(!session.atPrompt)
    }

    // MARK: Folder

    private var folderChip: some View {
        let current = session.currentDirectory ?? NSHomeDirectory()
        return ChipButton(icon: "folder", text: ChipFilter.folderName(current, home: NSHomeDirectory()),
                          maxWidth: 200, truncation: .tail, help: current) { dismiss in
            var items: [PickerItem] = []
            if current != "/" {
                let parent = (current as NSString).deletingLastPathComponent
                items.append(PickerItem(id: "..", label: "..", icon: "arrow.turn.left.up", searchable: false) {
                    cd(parent.isEmpty ? "/" : parent)
                })
            }
            if let parent = session.subfoldersParent, parent == current {
                items += session.subfolders.map { name in
                    PickerItem(id: name, label: name, icon: "folder") { cd((parent as NSString).appendingPathComponent(name)) }
                }
            }
            return PickerList(placeholder: "Search folders", items: items,
                              note: session.subfoldersTruncated ? "Showing the first \(TerminalSession.subfolderLimit) folders" : nil,
                              emptyText: "No folders here", dismiss: dismiss)
        }
    }

    // MARK: Branch

    private func branchChip(_ branch: String) -> some View {
        ChipButton(icon: "arrow.triangle.branch", text: branch, maxWidth: 220, truncation: .middle,
                   help: "Branch: \(branch)") { dismiss in
            let items = session.branches.map { name in
                PickerItem(id: name, label: name, icon: nil, isCurrent: name == branch) {
                    if name != branch { session.runCommand("git checkout \(ShellQuote.quote(name))") }
                }
            }
            return PickerList(placeholder: "Search branches", items: items,
                              createField: (placeholder: "New branch name", action: { name in
                                  guard !name.isEmpty else { return "Enter a branch name." }
                                  session.runCommand("git checkout -b \(ShellQuote.quote(name))")
                                  return nil
                              }),
                              emptyText: "No local branches", dismiss: dismiss)
        }
    }

    // MARK: Node

    private func nodeChip(_ node: String) -> some View {
        ChipButton(icon: "hexagon", text: "node \(node)", maxWidth: 160, truncation: .tail,
                   help: "Node version (nvm)") { dismiss in
            var items = session.installedNodeVersions.map { version in
                PickerItem(id: version, label: version, icon: nil, isCurrent: version == node) {
                    if version != node { session.runCommand("nvm use \(ShellQuote.quote(version))") }
                }
            }
            items.append(PickerItem(id: "system", label: "system", icon: nil, isCurrent: node == "system") {
                if node != "system" { session.runCommand("nvm use system") }
            })
            return PickerList(placeholder: "Search versions", items: items,
                              emptyText: "No versions installed with nvm", dismiss: dismiss)
        }
    }

    // MARK: Actions

    private func cd(_ path: String) {
        session.runCommand("cd \(ShellQuote.quote(path))")
    }

}

/// One choice in a chip picker.
struct PickerItem: Identifiable {
    let id: String
    let label: String
    var icon: String?
    var isCurrent = false
    /// Non-searchable items (e.g. "..") are shown only while the search is empty.
    var searchable = true
    let action: () -> Void
}

/// A chip that opens a dropdown picker.
struct ChipButton<Picker: View>: View {
    let icon: String
    let text: String
    let maxWidth: CGFloat
    let truncation: Text.TruncationMode
    let help: String
    @ViewBuilder let picker: (_ dismiss: @escaping () -> Void) -> Picker

    @State private var anchor = DropdownAnchor()

    var body: some View {
        Button(action: open) {
            HStack(spacing: 4) {
                Image(systemName: icon).font(.system(size: 10, weight: .medium))
                Text(text)
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .lineLimit(1)
                    .truncationMode(truncation)
                Image(systemName: "chevron.down").font(.system(size: 7, weight: .bold)).opacity(0.6)
            }
            .foregroundStyle(.primary.opacity(0.85))
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            // Hug the content, but never wider than maxWidth (long text truncates).
            .frame(maxWidth: maxWidth, alignment: .leading)
            .fixedSize(horizontal: true, vertical: false)
            .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Color.primary.opacity(0.09)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.hoverPlain)
        .help(help)
        .dropdownAnchor(anchor)
        #if DEBUG
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("aeot.debug.openChip"))) { note in
            if (note.object as? String) == icon { open() }
        }
        #endif
    }

    private func open() {
        let content = AnyView(DropdownChrome { picker { DropdownController.shared.close() } })
        _ = DropdownController.shared.toggle(from: anchor.view, content: content, onClose: {})
    }
}

/// Searchable, height-limited list for a chip dropdown. ↑↓ move, Enter picks (the first
/// match by default), Esc closes.
struct PickerList: View {
    let placeholder: String
    let items: [PickerItem]
    var footer: [PickerItem] = []
    var note: String? = nil
    /// An inline "create" field under the list (e.g. New Branch); returns an error or nil.
    var createField: (placeholder: String, action: (String) -> String?)? = nil
    let emptyText: String
    let dismiss: () -> Void
    @State private var createText = ""
    @State private var createError: String?

    @State private var query = ""
    @State private var highlighted: String?
    @FocusState private var searchFocused: Bool

    private static let rowHeight: CGFloat = 26
    private static let maxListHeight: CGFloat = 280

    private var shown: [PickerItem] {
        let q = query.trimmingCharacters(in: .whitespaces)
        if q.isEmpty { return items }
        let labels = Set(ChipFilter.filter(items.filter(\.searchable).map(\.label), query: q))
        return items.filter { $0.searchable && labels.contains($0.label) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").font(.system(size: 11)).foregroundStyle(.secondary)
                TextField(placeholder, text: $query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .focused($searchFocused)
                    .focusEffectDisabled()
                    .onSubmit(pickHighlighted)
                    .onKeyPress(.downArrow) { move(1); return .handled }
                    .onKeyPress(.upArrow) { move(-1); return .handled }
                    .onChange(of: query) { highlighted = shown.first?.id }
            }
            .padding(.horizontal, 12)
            .frame(height: 34)
            divider
            if shown.isEmpty {
                Text(items.isEmpty ? emptyText : "No matches")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .padding(12)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            ForEach(shown) { row($0).id($0.id) }
                        }
                        .padding(5)
                    }
                    .frame(height: min(CGFloat(shown.count) * Self.rowHeight + 10, Self.maxListHeight))
                    .onChange(of: highlighted) { if let h = highlighted { proxy.scrollTo(h) } }
                }
            }
            if let note {
                Text(note).font(.caption).foregroundStyle(.secondary).padding(.horizontal, 12).padding(.bottom, 6)
            }
            if !footer.isEmpty {
                divider
                VStack(spacing: 0) { ForEach(footer) { row($0) } }.padding(5)
            }
            if let createField {
                divider
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Image(systemName: "plus").font(.system(size: 11)).foregroundStyle(.secondary)
                        TextField(createField.placeholder, text: $createText)
                            .textFieldStyle(.plain)
                            .font(.system(size: 12))
                            .focusEffectDisabled()
                            .onSubmit { submitCreate(createField.action) }
                        if !createText.isEmpty {
                            Button("Create") { submitCreate(createField.action) }.controlSize(.small)
                        }
                    }
                    .frame(height: 24)
                    if let createError { Text(createError).font(.system(size: 11)).foregroundStyle(.red) }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
            }
        }
        .frame(width: 280)
        .onAppear {
            searchFocused = true
            highlighted = items.first(where: \.isCurrent)?.id ?? shown.first?.id
        }
    }

    private var divider: some View {
        Rectangle().fill(Color.primary.opacity(0.1)).frame(height: 1)
    }

    private func row(_ item: PickerItem) -> some View {
        DropdownRow(title: item.label, icon: item.icon, isChecked: item.isCurrent, monospaced: true,
                    isHighlighted: highlighted == item.id,
                    onHover: { if $0 { highlighted = item.id } }) { choose(item) }
    }

    private func move(_ step: Int) {
        let all = shown + footer
        guard !all.isEmpty else { return }
        let i = all.firstIndex { $0.id == highlighted } ?? (step > 0 ? -1 : all.count)
        highlighted = all[(i + step + all.count) % all.count].id
    }

    private func pickHighlighted() {
        let all = shown + footer
        if let item = all.first(where: { $0.id == highlighted }) ?? shown.first { choose(item) }
    }

    private func submitCreate(_ action: (String) -> String?) {
        createError = action(createText.trimmingCharacters(in: .whitespaces))
        if createError == nil { dismiss() }
    }

    private func choose(_ item: PickerItem) {
        dismiss()
        // Let the popover close before the action (some open their own dialogs).
        DispatchQueue.main.async { item.action() }
    }
}
