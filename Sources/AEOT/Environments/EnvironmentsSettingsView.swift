import AEOTCore
import SwiftUI

/// Settings → Environments / Aliases: global sets and their entries. Everything is edited
/// in place (no extra dialogs).
struct EnvironmentsSettingsView: View {
    let kind: VarKind
    private var store: EnvironmentStore { kind.store }

    @State private var selection: UUID?
    @State private var search = ""
    @State private var creating = false
    @State private var renaming = false
    @State private var confirmingDelete = false
    @State private var addingEntry = false
    @State private var notice: String?
    /// A picked .env waiting for the preview: into a set (its id), or as a new set (nil).
    @State private var pendingImport: (PendingDotEnvImport, UUID?)?

    private var selected: EnvironmentSet? { store.environment(selection) }

    /// The page's own name (the list's title and the back button's label).
    private var pageTitle: String { kind == .environment ? "Environments" : "Aliases" }

    var body: some View {
        Group {
            if let set = selected {
                detail(set).onExitCommand(perform: back)
            } else {
                list
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        #if DEBUG
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("aeot.debug.settingsOpenFirst"))) { _ in
            open(store.environments.first?.id)
        }
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("aeot.debug.settingsNewForm"))) { _ in
            creating = true
        }
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("aeot.debug.settingsDelete"))) { _ in
            confirmingDelete = true
        }
        .onChange(of: SettingsDebugState.describe(detail: selection != nil, form: creating, confirm: confirmingDelete), initial: true) { _, state in
            SettingsDebugState.current = state
        }
        #endif
    }

    // MARK: List (full width; click a set to open it)

    private var list: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                SettingsHeaderRow {
                    Text(kind == .environment ? "Global environments that tabs can inherit."
                         : "Global alias sets that tabs can inherit.")
                        .font(.callout).foregroundStyle(.secondary)
                } buttons: {
                    if kind.supportsDotEnv {
                        Button("Import .env\u{2026}") { importAsNew() }
                    }
                    Button("New \(kind.setNoun)") { creating = true; notice = nil }
                        .disabled(creating)
                }
                if creating {
                    InlineNameField(placeholder: "\(kind.setNoun) name", confirmTitle: "Create",
                                    onCommit: { name in create(name) }, onCancel: { creating = false })
                }
                importPreview(for: nil)
                if let notice { Text(notice).font(.system(size: 11)).foregroundStyle(.secondary) }
                if store.environments.isEmpty && !creating {
                    SettingsEmptyList(icon: kind.settingsIcon, title: "No \(kind.setNounPlural)",
                                      detail: kind.supportsDotEnv ? "Create one, or import a .env file." : "Create one to get started.")
                } else {
                    SettingsRowGroup {
                        ForEach(store.environments) { set in
                            SettingsRow(title: set.name,
                                        subtitle: set.variables.count == 1 ? "1 \(kind.noun.lowercased())" : "\(set.variables.count) \(kind.nounPlural)") {
                                open(set.id)
                            }
                            .contextMenu {
                                Button("Open") { open(set.id) }
                                Button("Duplicate") { duplicate(set) }
                                Button("Rename") { open(set.id); renaming = true }
                                Divider()
                                Button("Delete", role: .destructive) { open(set.id); confirmingDelete = true }
                            }
                            if set.id != store.environments.last?.id { Divider().padding(.leading, 12) }
                        }
                    }
                }
            }
            .padding(20)
        }
    }

    /// Shows a set's page (nil: back to the list), with no half-finished form open.
    private func open(_ id: UUID?) {
        renaming = false
        confirmingDelete = false
        addingEntry = false
        search = ""
        selection = id
    }

    private func back() { open(nil) }

    // MARK: Detail (full width)

    private func detail(_ set: EnvironmentSet) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            SettingsBackButton(title: pageTitle, action: back)
            if renaming {
                InlineNameField(placeholder: "\(kind.setNoun) name", initial: set.name, confirmTitle: "Rename",
                                onCommit: { name in rename(set, to: name) }, onCancel: { renaming = false })
            } else {
                SettingsHeaderRow {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(set.name).font(.title2.weight(.semibold))
                        Text("Tabs that inherit this \(kind.setNoun.lowercased()) pick up changes before their next command.")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                } buttons: {
                    Button("Rename") { renaming = true }
                    Button("Duplicate") { duplicate(set) }
                    Button("Delete", role: .destructive) { confirmingDelete = true }
                }
            }
            if confirmingDelete {
                InlineConfirm(message: "Delete \u{201C}\(set.name)\u{201D}?",
                              detail: "Tabs that inherit it will keep only their own \(kind.nounPlural).",
                              confirmTitle: "Delete", destructive: true,
                              onConfirm: { delete(set) }, onCancel: { confirmingDelete = false })
            }
            let shown = EnvSearch.filter(set.variables, query: search, name: \.name, values: \.values)
            if !set.variables.isEmpty { VariableSearchField(text: $search, placeholder: "Search \(kind.nounPlural)") }
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if set.variables.isEmpty {
                        Text("No \(kind.nounPlural) yet.").foregroundStyle(.secondary).padding(10)
                    } else if shown.isEmpty {
                        NoVariableMatches(query: search).padding(.horizontal, 10)
                    }
                    ForEach(shown) { variable in
                        VariableRow(variable: variable, singleValue: kind == .alias,
                                    onUpdate: { v in edit(set) { try? $0.upsert(v, isValid: kind.isValid) } },
                                    onDelete: { edit(set) { $0.removeVariable(variable.name) } },
                                    onRename: { new in renameEntry(variable.name, to: new, in: set) })
                            .padding(.horizontal, 10)
                        if variable.id != shown.last?.id { Divider() }
                    }
                }
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.04)))
            }
            if addingEntry {
                InlineAddVariable(kind: kind, taken: Set(set.variables.map(\.name)),
                                  onAdd: { name, value in
                                      edit(set) { try? $0.upsert(EnvVariable(name: name, values: [value]), isValid: kind.isValid) }
                                      addingEntry = false
                                  },
                                  onCancel: { addingEntry = false })
            }
            importPreview(for: set.id)
            if let notice { Text(notice).font(.system(size: 11)).foregroundStyle(.secondary) }
            SettingsButtonRow {
                Button("Add \(kind.noun)") { addingEntry = true; notice = nil }.disabled(addingEntry)
                if kind.supportsDotEnv {
                    Button("Import .env\u{2026}") { importInto(set) }
                    Button("Export .env\u{2026}") {
                        if let message = EnvPrompts.exportDotEnv(set.variables, suggestedName: EnvPrompts.exportFileName(set.name)) { notice = message }
                    }
                    .disabled(set.variables.isEmpty)
                }
            }
        }
        .padding(20)
        .id(set.id)
    }

    // MARK: Actions

    private func edit(_ set: EnvironmentSet, _ change: (inout EnvironmentSet) -> Void) {
        guard var current = store.environment(set.id) else { return }
        change(&current)
        store.update(current)
    }

    private func create(_ name: String) -> String? {
        do {
            let set = try store.create(name: name, variables: [])
            creating = false
            open(set.id)
            return nil
        } catch { return nameError(error, name) }
    }

    private func rename(_ set: EnvironmentSet, to name: String) -> String? {
        do {
            try store.rename(set.id, to: name)
            renaming = false
            return nil
        } catch { return nameError(error, name) }
    }

    private func renameEntry(_ old: String, to new: String, in set: EnvironmentSet) -> String? {
        if new == old { return nil }
        if let problem = VarNameCheck.problem(new, kind: kind, taken: Set(set.variables.map(\.name)).subtracting([old])) { return problem }
        edit(set) { try? $0.renameVariable(from: old, to: new, isValid: kind.isValid) }
        return nil
    }

    private func nameError(_ error: Error, _ name: String) -> String {
        (error as? WorkspaceError) == .nameTaken
            ? "\u{201C}\(name.trimmingCharacters(in: .whitespaces))\u{201D} already exists."
            : "Enter a name."
    }

    private func duplicate(_ set: EnvironmentSet) {
        if let copy = store.duplicate(set.id) { open(copy.id) }
    }

    private func delete(_ set: EnvironmentSet) {
        store.delete(set.id)
        confirmingDelete = false
        selection = nil
    }

    /// Picks a file, then shows the inline preview; a new set is made on "Import".
    private func importAsNew() {
        notice = nil
        pendingImport = PendingDotEnvImport(EnvPrompts.chooseDotEnv()).map { ($0, nil) }
    }

    private func importInto(_ set: EnvironmentSet) {
        notice = nil
        pendingImport = PendingDotEnvImport(EnvPrompts.chooseDotEnv()).map { ($0, set.id) }
    }

    /// The previewed import: into a set (its id) or as a new set (nil).
    private func applyImport(_ pending: PendingDotEnvImport, into setID: UUID?, pairs: [(String, String)], skipped: Int) {
        pendingImport = nil
        var imported = 0
        if let setID, let set = store.environment(setID) {
            edit(set) { imported = EnvImport.merge(pairs, into: &$0.variables) }
        } else {
            var vars: [EnvVariable] = []
            imported = EnvImport.merge(pairs, into: &vars)
            if let set = try? store.create(name: store.uniqueName(pending.fileName), variables: vars) { open(set.id) }
        }
        notice = EnvPrompts.importSummary(imported: imported, skipped: skipped)
    }

    @ViewBuilder
    private func importPreview(for setID: UUID?) -> some View {
        if let (pending, target) = pendingImport, target == setID {
            DotEnvImportPreview(pending: pending,
                                onImport: { pairs, skipped in applyImport(pending, into: target, pairs: pairs, skipped: skipped) },
                                onCancel: { pendingImport = nil })
                .id(pending.id)
        }
    }
}
