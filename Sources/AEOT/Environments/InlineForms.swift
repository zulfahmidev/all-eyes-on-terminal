import AEOTCore
import SwiftUI

/// A confirmation shown in place (instead of a modal alert). It holds no Return/Esc
/// shortcut: it sits beside the terminal, and keys typed there must never confirm (or
/// cancel) it. Esc cancels only while focus is inside it.
struct InlineConfirm: View {
    let message: String
    var detail: String? = nil
    let confirmTitle: String
    var destructive = false
    let onConfirm: () -> Void
    let onCancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(message).font(.system(size: 12, weight: .semibold)).fixedSize(horizontal: false, vertical: true)
            if let detail { Text(detail).font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
            HStack {
                Spacer()
                Button("Cancel", action: onCancel)
                Button(confirmTitle, role: destructive ? .destructive : nil, action: onConfirm)
            }
            .controlSize(.small)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 8).fill((destructive ? Color.red : Color.accentColor).opacity(0.12)))
        .onExitCommand(perform: onCancel)
    }
}

/// One-line name field with OK/Cancel and an inline error (instead of a prompt dialog).
struct InlineNameField: View {
    let placeholder: String
    var initial = ""
    var confirmTitle = "Save"
    /// Returns an error message, or nil when the name was accepted.
    let onCommit: (String) -> String?
    let onCancel: () -> Void

    @State private var text = ""
    @State private var error: String?
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                TextField(placeholder, text: $text)
                    .textFieldStyle(.roundedBorder)
                    .focused($focused)
                    .onSubmit(commit)
                    .onExitCommand(perform: onCancel)
                Button(confirmTitle, action: commit).controlSize(.small)
                Button("Cancel", action: onCancel).controlSize(.small)
            }
            if let error { Text(error).font(.system(size: 11)).foregroundStyle(.red) }
        }
        .onAppear { text = initial; focused = true }
    }

    private func commit() { error = onCommit(text) }
}

/// Inline "add variable / alias" form: name + value.
struct InlineAddVariable: View {
    let kind: VarKind
    let taken: Set<String>
    let onAdd: (String, String) -> Void
    let onCancel: () -> Void

    @State private var name = ""
    @State private var value = ""
    @State private var error: String?
    @FocusState private var nameFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            TextField(kind.namePlaceholder, text: $name)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 12, design: .monospaced))
                .focused($nameFocused)
                .onSubmit(add)
            TextField(kind.valuePlaceholder, text: $value)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 12, design: .monospaced))
                .onSubmit(add)
            HStack {
                Text(error ?? kind.nameRules).font(.system(size: 10)).foregroundStyle(error == nil ? Color.secondary : .red)
                Spacer()
                Button("Cancel", action: onCancel)
                Button("Add", action: add)  // Return in either field adds (onSubmit)
            }
            .controlSize(.small)
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.05)))
        .onAppear { nameFocused = true }
        .onExitCommand(perform: onCancel)
    }

    private func add() {
        let clean = name.trimmingCharacters(in: .whitespaces)
        if let problem = VarNameCheck.problem(clean, kind: kind, taken: taken) { error = problem; return }
        onAdd(clean, value)
    }
}

/// Name validation messages shared by the inline forms.
@MainActor
enum VarNameCheck {
    static func problem(_ name: String, kind: VarKind, taken: Set<String>) -> String? {
        if name.isEmpty { return "Enter a name." }
        if !kind.isValid(name) {
            return kind == .environment && EnvName.isReserved(name)
                ? "\u{201C}\(name)\u{201D} is used by AEOT or zsh itself."
                : "\u{201C}\(name)\u{201D} is not a valid \(kind.noun.lowercased()) name."
        }
        if taken.contains(name) { return "\u{201C}\(name)\u{201D} already exists." }
        return nil
    }
}
