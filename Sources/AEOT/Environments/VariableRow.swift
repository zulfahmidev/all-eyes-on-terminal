import AppKit
import AEOTCore
import SwiftUI

/// One variable: name, its active value (pick from the list), and an expandable editor
/// for the values. Used by the tab inspector and by Settings → Environments.
struct VariableRow: View {
    let variable: EnvVariable
    /// Shown under the name (e.g. "Overridden", "Tab only"); nil for none.
    var badge: String? = nil
    /// Aliases have exactly one value: shown as a single editable field.
    var singleValue = false
    /// Aliases: runs it in the tab (nil: no ▶, e.g. in Settings).
    var onRun: (() -> Void)? = nil
    /// False while a command runs (the tab can't take another).
    var runEnabled = true
    var onUpdate: (EnvVariable) -> Void
    var onReset: (() -> Void)? = nil
    var onDelete: (() -> Void)? = nil
    /// Renames inline; returns an error message, or nil on success.
    var onRename: ((String) -> String?)? = nil

    @State private var expanded = false
    @State private var renaming = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if renaming, let onRename {
                InlineNameField(placeholder: "Name", initial: variable.name, confirmTitle: "Rename",
                                onCommit: { name in
                                    let error = onRename(name.trimmingCharacters(in: .whitespaces))
                                    if error == nil { renaming = false }
                                    return error
                                },
                                onCancel: { renaming = false })
            } else {
                header
            }
            if singleValue {
                ValueField(value: variable.value ?? "", isActive: true, canDelete: false, showsRadio: false,
                           placeholder: "command",
                           onSelect: {}, onCommit: { text in onUpdate(EnvVariable(name: variable.name, values: [text])) },
                           onDelete: {})
            } else if expanded {
                valuesEditor.padding(.leading, 18)
            }
        }
        .padding(.vertical, 4)
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            if !singleValue {
                Button {
                    withAnimation(.easeInOut(duration: 0.15)) { expanded.toggle() }
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .semibold))
                        .rotationEffect(.degrees(expanded ? 90 : 0))
                        .frame(width: 12)
                }
                .buttonStyle(.hoverPlain)
                .foregroundStyle(.secondary)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(variable.name)
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .lineLimit(1)
                if let badge {
                    Text(badge).font(.system(size: 10)).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 6)
            if !singleValue { valuePicker }
            if singleValue {
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(variable.value ?? "", forType: .string)
                } label: { Image(systemName: "doc.on.doc") }
                    .buttonStyle(.borderless).hoverHighlight()
                    .help("Copy the command")
                    .disabled((variable.value ?? "").isEmpty || !runEnabled)
            }
            if let onRun {
                Button(action: onRun) { Image(systemName: "play.fill") }
                    .buttonStyle(.borderless).hoverHighlight()
                    .help(AliasArgs.usesArguments(variable.value ?? "")
                          ? "Put \u{201C}\(variable.name) \u{201D} in the command box to add its arguments"
                          : "Run in this tab")
                    .disabled((variable.value ?? "").isEmpty || !runEnabled)
            }
            if let onReset {
                Button(action: onReset) { Image(systemName: "arrow.uturn.backward") }
                    .buttonStyle(.borderless).hoverHighlight()
                    .help("Reset to the inherited value")
            }
            if !moreEntries.isEmpty {
                DropdownButton(help: "More") {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 24, height: 22)
                        .contentShape(Rectangle())
                } menu: { dismiss in
                    DropdownMenuList(entries: moreEntries, minWidth: 150, dismiss: dismiss)
                }
            }
        }
    }

    private var moreEntries: [DropdownEntry] {
        var entries: [DropdownEntry] = []
        if onRename != nil { entries.append(.item("Rename", icon: "pencil") { renaming = true }) }
        if let onDelete {
            entries.append(.separator)
            entries.append(.item("Delete", icon: "trash", destructive: true, action: onDelete))
        }
        return entries
    }

    /// With several values: a dropdown to pick the active one. With one value there is
    /// nothing to pick, so clicking it opens the editor (where values are added).
    @ViewBuilder
    private var valuePicker: some View {
        if variable.values.count > 1 {
            DropdownButton(help: "Choose the active value") {
                valueLabel(chevron: true)
            } menu: { dismiss in
                DropdownMenuList(entries: valueEntries, minWidth: 180, maxWidth: 320, dismiss: dismiss)
            }
        } else {
            Button {
                withAnimation(.easeInOut(duration: 0.15)) { expanded.toggle() }
            } label: {
                valueLabel(chevron: false)
            }
            .buttonStyle(.hoverPlain)
            .help("Edit the value")
        }
    }

    private func valueLabel(chevron: Bool) -> some View {
        HStack(spacing: 4) {
            Text(display(variable.value ?? ""))
                .font(.system(size: 11, design: .monospaced))
                .lineLimit(1)
                .truncationMode(.middle)
            if chevron {
                Image(systemName: "chevron.down").font(.system(size: 7, weight: .bold)).foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 6)
        .frame(maxWidth: 150, minHeight: 22, alignment: .trailing)
        .contentShape(Rectangle())
    }

    private var valueEntries: [DropdownEntry] {
        variable.values.enumerated().map { index, value in
            DropdownEntry.item(display(value), checked: index == variable.selectedIndex) {
                var v = variable; v.select(index); onUpdate(v)
            }
        }
    }

    private var valuesEditor: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(Array(variable.values.enumerated()), id: \.offset) { index, value in
                ValueField(value: value, isActive: index == variable.selectedIndex, canDelete: variable.values.count > 1,
                           onSelect: { var v = variable; v.select(index); onUpdate(v) },
                           onCommit: { text in var v = variable; v.setValue(text, at: index); onUpdate(v) },
                           onDelete: { var v = variable; v.remove(valueAt: index); onUpdate(v) })
            }
            Button {
                addValue()
            } label: {
                Label("Add Value", systemImage: "plus").font(.system(size: 11))
            }
            .buttonStyle(.borderless).hoverHighlight()
        }
    }

    /// Adds an empty value without making it active (the user picks it once filled in).
    /// The only way to add one: the "Add Value" button under the open editor.
    private func addValue() {
        var v = variable
        v.values.append("")
        onUpdate(v)
    }

    private func display(_ value: String) -> String {
        value.isEmpty ? "(empty)" : value.replacingOccurrences(of: "\n", with: "\u{23CE}")
    }
}

/// One editable value with a radio to make it active.
private struct ValueField: View {
    let value: String
    let isActive: Bool
    let canDelete: Bool
    var showsRadio = true
    var placeholder = "value"
    let onSelect: () -> Void
    let onCommit: (String) -> Void
    let onDelete: () -> Void

    @State private var text = ""
    @State private var pendingCommit: Task<Void, Never>?
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 6) {
            if showsRadio {
                Button(action: onSelect) {
                    Image(systemName: isActive ? "largecircle.fill.circle" : "circle")
                        .foregroundStyle(isActive ? Color.accentColor : .secondary)
                }
                .buttonStyle(.hoverPlain)
                .help("Use this value")
            }
            TextField(placeholder, text: $text)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 11, design: .monospaced))
                .focused($focused)
                .onSubmit { commit() }
                // Saved shortly after typing pauses (each save rewrites the env files of
                // every tab using it), and right away when the field loses focus or goes away.
                .onChange(of: text) { scheduleCommit() }
                .onChange(of: focused) { if !focused { commit() } }
            if showsRadio {
                Button(action: onDelete) { Image(systemName: "minus.circle") }
                    .buttonStyle(.borderless).hoverHighlight()
                    .disabled(!canDelete)
                    .help("Remove this value")
            }
        }
        .onAppear { text = value }
        .onDisappear { commit() }
        .onChange(of: value) { if !focused { text = value } }
    }

    private func scheduleCommit() {
        pendingCommit?.cancel()
        pendingCommit = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            commit()
        }
    }

    private func commit() {
        pendingCommit?.cancel()
        pendingCommit = nil
        if text != value { onCommit(text) }
    }
}
