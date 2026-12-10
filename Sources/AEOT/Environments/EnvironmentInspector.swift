import AppKit
import AEOTCore
import SwiftUI
import UniformTypeIdentifiers

/// Right-hand panel for the selected tab: its name and its environment.
struct EnvironmentInspector: View {
    @Bindable var session: TerminalSession
    private let globals = AppEnvironments.store
    @State private var search = ""

    @AppStorage("inspectorTab") private var tabRaw = InspectorTab.general.rawValue
    private var tab: InspectorTab { InspectorTab(rawValue: tabRaw) ?? .general }

    var body: some View {
        VStack(spacing: 0) {
            InspectorTabBar(selection: $tabRaw)
                .zIndex(1)  // the hovered icon's name hangs over the page below
            Divider()
            switch tab {
            case .general: scroll { GeneralInspector(session: session, tabRaw: $tabRaw) }
            case .environment: scroll { TabVariablesSection(kind: .environment, session: session) }
            case .sourceControl: SourceControlView(session: session, model: session.sourceControl)
            case .graph: GraphView(session: session, model: session.graph)
            case .aliases: scroll { TabVariablesSection(kind: .alias, session: session) }
            case .ai: AIChatView(session: session)
            case .notes: NotesView(session: session)
            }
        }
        .frame(minWidth: 260)
        // git status is skipped while its result isn't shown; catch up when it is.
        .onAppear { session.refreshSourceControlIfShown() }
        .onChange(of: tabRaw) { session.refreshSourceControlIfShown() }
    }

    private func scroll<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) { content() }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }


    // MARK: Bindings & actions

    private var nameBinding: Binding<String> {
        Binding(get: { session.customName ?? "" },
                set: { session.customName = $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 })
    }






    private func section<Content: View>(_ title: String, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.secondary)
            content()
        }
    }
}

/// Prompts shared by the inspector and Settings.
@MainActor
enum EnvPrompts {
    /// Lets the user pick a .env file; returns its parsed pairs, skipped line count and file name.
    static func chooseDotEnv() -> (pairs: [(String, String)], skipped: Int, fileName: String)? {
        #if DEBUG
        if let path = DebugDriver.nextImportPath() {
            guard let text = try? String(contentsOfFile: path, encoding: .utf8) else { return nil }
            let r = DotEnvParser.parse(text)
            return (r.pairs, r.skipped, (path as NSString).lastPathComponent)
        }
        #endif
        let panel = NSOpenPanel()
        panel.title = "Import .env File"
        panel.showsHiddenFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        // An unreadable file imports nothing; the summary then says "Imported 0 variables".
        let text = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
        let r = DotEnvParser.parse(text)
        return (r.pairs, r.skipped, url.lastPathComponent)
    }

    /// Saves the variables' active values as a .env file (0600; the folder is left as it
    /// is). Returns the inline notice, or nil when cancelled.
    static func exportDotEnv(_ variables: [EnvVariable], suggestedName: String) -> String? {
        let pairs = variables.compactMap { v in v.value.map { (v.name, $0) } }
        let text = DotEnvWriter.write(pairs, header: "Exported from AEOT")
        var target: URL?
        #if DEBUG
        if let path = DebugDriver.nextExportPath() { target = URL(fileURLWithPath: path) }
        #endif
        if target == nil {
            let panel = NSSavePanel()
            panel.title = "Export .env File"
            panel.message = "Saves the active value of each variable. The file can contain secrets."
            panel.nameFieldStringValue = suggestedName
            panel.showsHiddenFiles = true
            panel.canCreateDirectories = true
            guard panel.runModal() == .OK, let url = panel.url else { return nil }
            target = url
        }
        guard let url = target else { return nil }
        do {
            try PrivateFile.write(Data(text.utf8), to: url, securingFolder: false)
        } catch {
            return "Couldn\u{2019}t export: \(error.localizedDescription)"
        }
        let vars = pairs.count == 1 ? "1 variable" : "\(pairs.count) variables"
        return "Exported \(vars) to \(url.lastPathComponent)."
    }

    /// A file name for an export, e.g. "api-core.env".
    static func exportFileName(_ name: String) -> String {
        let safe = name.map { $0.isLetter || $0.isNumber || "-_.".contains($0) ? $0 : "-" }
        let base = String(safe).trimmingCharacters(in: CharacterSet(charactersIn: "-."))
        return (base.isEmpty ? "environment" : base) + ".env"
    }

    /// e.g. "Imported 12 variables, skipped 1 line." (shown inline, not in an alert).
    static func importSummary(imported: Int, skipped: Int) -> String {
        let vars = imported == 1 ? "1 variable" : "\(imported) variables"
        let lines = skipped == 1 ? "1 line" : "\(skipped) lines"
        return skipped > 0 ? "Imported \(vars), skipped \(lines)." : "Imported \(vars)."
    }

}

extension TerminalSession {
    /// Imports pairs into this tab: existing (or inherited) names get the value added and
    /// made active (inherited ones become overrides); new names become tab-only variables.
    @discardableResult
    func importDotEnv(_ pairs: [(String, String)]) -> Int {
        let global = inheritedEnvironment
        var env = environment
        var names = Set<String>()
        for (name, value) in pairs {
            names.insert(name)
            if env.variable(named: name) != nil || global?.variable(named: name) != nil {
                env.edit(name, global: global) { $0.add(value: value, select: true) }
            } else {
                env.override(EnvVariable(name: name, values: [value]))
            }
        }
        environment = env
        return names.count
    }
}
