import AEOTCore
import SwiftUI

/// A tab's environment variables or aliases: inherit a global set, override, reset,
/// tab-only entries, search, and (for the environment) .env import.
struct TabVariablesSection: View {
    let kind: VarKind
    @Bindable var session: TerminalSession
    @State private var search = ""
    @State private var adding = false
    @State private var notice: String?
    @State private var pendingImport: PendingDotEnvImport?

    private var tabVars: TabEnvironment { session.tabVariables(kind) }
    private var inherited: EnvironmentSet? { session.inherited(kind) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(kind.sectionTitle)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.secondary)
            HStack(spacing: 8) {
                Text("Inherit").font(.system(size: 12))
                DropdownPicker(selection: inheritBinding,
                               options: [(UUID?.none, "None")] + kind.store.environments.map { (UUID?.some($0.id), $0.name) },
                               separatorsAfter: [0], minWidth: 140)
                Spacer(minLength: 0)
            }

            let resolved = tabVars.resolved(global: inherited)
            let shown = EnvSearch.filter(resolved, query: search, name: \.variable.name, values: \.variable.values)
            if resolved.isEmpty {
                Text(kind.emptyTabText).font(.callout).foregroundStyle(.secondary).padding(.vertical, 4)
            } else {
                VariableSearchField(text: $search, placeholder: "Search \(kind.nounPlural)")
                if shown.isEmpty {
                    NoVariableMatches(query: search)
                } else {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(shown) { item in
                            row(item)
                            if item.id != shown.last?.id { Divider() }
                        }
                    }
                }
            }

            if adding {
                InlineAddVariable(kind: kind, taken: takenNames,
                                  onAdd: { name, value in
                                      mutate { $0.override(EnvVariable(name: name, values: [value]), isValid: kind.isValid) }
                                      adding = false
                                  },
                                  onCancel: { adding = false })
            }
            if let pending = pendingImport {
                DotEnvImportPreview(pending: pending,
                                    onImport: { pairs, skipped in
                                        notice = EnvPrompts.importSummary(imported: session.importDotEnv(pairs), skipped: skipped)
                                        pendingImport = nil
                                    },
                                    onCancel: { pendingImport = nil })
                    .id(pending.id)
            }
            if let notice {
                Text(notice).font(.system(size: 11)).foregroundStyle(.secondary)
            }
            // One row when it fits; otherwise Reset All goes to a second row (no cut-off labels).
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    mainButtons
                    Spacer(minLength: 8)
                    resetButton(resolved)
                }
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) { mainButtons }
                    resetButton(resolved)
                }
            }
            .controlSize(.small)

            Label("Applies to the next command.", systemImage: "info.circle")
                .font(.caption)
                .foregroundStyle(.secondary)
            if kind == .alias {
                Label("Arguments go at the end, or use $1, $2, $@ to place them.", systemImage: "chevron.left.forwardslash.chevron.right")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        #if DEBUG
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("aeot.debug.exportEnv"))) { _ in
            if kind == .environment { exportDotEnv() }
        }
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("aeot.debug.importEnv"))) { _ in
            if kind == .environment { importDotEnv() }
        }
        #endif
    }

    @ViewBuilder
    private var mainButtons: some View {
        Button("Add \(kind.noun)") { adding = true; notice = nil }.disabled(adding).fixedSize()
        if kind.supportsDotEnv {
            Button("Import .env\u{2026}") { importDotEnv() }.fixedSize()
            Button("Export .env\u{2026}") { exportDotEnv() }.disabled(tabVars.resolved(global: inherited).isEmpty).fixedSize()
        }
    }

    private func resetButton(_ resolved: [ResolvedVariable]) -> some View {
        Button("Reset All") { mutate { $0.resetAll(global: inherited) } }
            .disabled(!resolved.contains { $0.origin == .overridden })
            .fixedSize()
    }

    @ViewBuilder
    private func row(_ item: ResolvedVariable) -> some View {
        let name = item.variable.name
        switch item.origin {
        case .inherited:
            VariableRow(variable: item.variable, badge: "From \(inherited?.name ?? kind.setNoun.lowercased())", singleValue: kind == .alias,
                        onRun: runAction(item.variable), runEnabled: session.atPrompt && session.mode == .input,
                        onUpdate: { v in mutate { $0.override(v, isValid: kind.isValid) } })
        case .overridden:
            VariableRow(variable: item.variable, badge: "Overridden", singleValue: kind == .alias,
                        onRun: runAction(item.variable), runEnabled: session.atPrompt && session.mode == .input,
                        onUpdate: { v in mutate { $0.override(v, isValid: kind.isValid) } },
                        onReset: { mutate { $0.reset(name) } })
        case .tabOnly:
            VariableRow(variable: item.variable, badge: "Tab only", singleValue: kind == .alias,
                        onRun: runAction(item.variable), runEnabled: session.atPrompt && session.mode == .input,
                        onUpdate: { v in mutate { $0.override(v, isValid: kind.isValid) } },
                        onDelete: { mutate { $0.removeVariable(name) } },
                        onRename: { new in rename(name, to: new) })
        }
    }

    private var inheritBinding: Binding<UUID?> {
        Binding(get: { inherited?.id }, set: { id in mutate { $0.inheritsFrom = id } })
    }

    private func mutate(_ change: (inout TabEnvironment) -> Void) {
        var value = tabVars
        change(&value)
        session.setTabVariables(kind, value)
    }

    private var takenNames: Set<String> { Set(tabVars.resolved(global: inherited).map(\.variable.name)) }

    /// Inline rename; returns an error message or nil.
    private func rename(_ old: String, to new: String) -> String? {
        if new == old { return nil }
        if let problem = VarNameCheck.problem(new, kind: kind, taken: takenNames.subtracting([old])) { return problem }
        mutate { try? $0.renameVariable(from: old, to: new, isValid: kind.isValid) }
        return nil
    }

    /// Aliases: ▶ runs it in this tab (nil for environment variables).
    private func runAction(_ variable: EnvVariable) -> (() -> Void)? {
        guard kind == .alias else { return nil }
        return { [session] in session.runAlias(variable.name, command: variable.value ?? "") }
    }

    private func exportDotEnv() {
        let variables = tabVars.resolved(global: inherited).map(\.variable)
        if let message = EnvPrompts.exportDotEnv(variables, suggestedName: EnvPrompts.exportFileName(session.folderTitle)) {
            notice = message
        }
    }

    /// Picks a file, then shows the inline preview (nothing is applied before "Import").
    private func importDotEnv() {
        notice = nil
        pendingImport = PendingDotEnvImport(EnvPrompts.chooseDotEnv())
    }
}
