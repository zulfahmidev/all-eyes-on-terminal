import AEOTCore
import SwiftUI

/// Settings → AI: which connection and model each feature uses, and the connections.
struct AISettingsView: View {
    private let store = AppAI.store
    @State private var selection: UUID?
    @State private var adding = false
    @State private var newKind = AIProviderKind.openAICompatible
    @State private var newName = ""
    @State private var addError: String?

    var body: some View {
        Group {
            if let c = store.connection(selection) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        SettingsBackButton(title: "AI") { selection = nil }
                        ConnectionDetail(connectionID: c.id, onDeleted: { selection = nil })
                            .id(c.id)
                    }
                    .padding(20)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .onExitCommand { selection = nil }
            } else {
                list
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onAppear { AppAI.detectClaudeCode() }
        #if DEBUG
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("aeot.debug.settingsOpenFirst"))) { _ in
            selection = store.connections.first?.id
        }
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("aeot.debug.settingsNewForm"))) { _ in
            adding = true; newName = "Test"; addError = nil
        }
        .onChange(of: SettingsDebugState.describe(detail: selection != nil, form: adding, confirm: false), initial: true) { _, state in
            SettingsDebugState.current = state
        }
        #endif
    }

    // MARK: List: features, then connections (click one to open its page)

    private var list: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                features
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("CONNECTIONS").font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
                        Spacer()
                        Button("Add Connection") { adding = true; newName = ""; addError = nil }
                            .disabled(adding)
                    }
                    if adding { addRow }
                    if store.connections.isEmpty && !adding {
                        SettingsEmptyList(icon: "sparkles", title: "No Connections",
                                          detail: "Install Claude Code, or add an Anthropic or OpenAI-compatible API.")
                    } else {
                        SettingsRowGroup {
                            ForEach(store.connections) { c in
                                SettingsRow(icon: icon(c.kind), title: c.name,
                                            subtitle: c.isBuiltIn ? "Built-in \u{00B7} \(c.kind.title)" : c.kind.title,
                                            action: { selection = c.id }) {
                                    if !c.isEnabled { Text("Off").font(.system(size: 11)).foregroundStyle(.secondary) }
                                }
                                if c.id != store.connections.last?.id { Divider().padding(.leading, 40) }
                            }
                        }
                    }
                }
            }
            .padding(20)
        }
    }

    // MARK: Features

    private var features: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("FEATURES").font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
            ForEach(AIFeature.allCases, id: \.self) { feature in
                FeatureRow(feature: feature)
            }
            Text("AEOT sends only the text you ask about (blocks, or the staged diff). Secrets from your environments are hidden before sending. The AI can\u{2019}t read files or run commands.")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var addRow: some View {
        // Stacked, so it fits a narrow panel: type + name, then the buttons, then any error.
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                DropdownPicker(selection: $newKind,
                               options: [(AIProviderKind.anthropic, AIProviderKind.anthropic.title),
                                         (AIProviderKind.openAICompatible, AIProviderKind.openAICompatible.title)])
                TextField("Name", text: $newName)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(add)
            }
            HStack(spacing: 8) {
                Button("Cancel") { adding = false }
                Button("Add", action: add)  // Return in the name field adds (onSubmit)
            }
            if let addError {
                Text(addError).font(.system(size: 11)).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
            }
        }
        .controlSize(.small)
    }

    private func add() {
        do {
            let c = try store.add(kind: newKind, name: newName, baseURL: nil)
            selection = c.id
            adding = false
        } catch AIConfigError.nameTaken {
            addError = "That name is already used."
        } catch {
            addError = "Please enter a name."
        }
    }

    private func icon(_ kind: AIProviderKind) -> String {
        switch kind {
        case .claudeCode: "terminal"
        case .anthropic: "sparkles"
        case .openAICompatible: "network"
        }
    }
}

/// One feature's connection + model.
private struct FeatureRow: View {
    let feature: AIFeature
    private let store = AppAI.store
    @State private var models: [String] = []

    private var choice: AIFeatureChoice { store.choice(feature) }
    private var connection: AIConnection? { store.connection(choice.connectionID) }

    var body: some View {
        // One row when the panel is wide; in a narrow one the name goes above its controls.
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                Text(feature.title).frame(width: 120, alignment: .leading)
                picker
                modelField
            }
            VStack(alignment: .leading, spacing: 6) {
                Text(feature.title).font(.system(size: 12, weight: .medium))
                picker
                modelField
            }
        }
        .task(id: connection?.id) {
            guard let connection else { models = []; return }
            models = (try? await AppAI.models(for: connection)) ?? []
        }
    }

    private var picker: some View {
        DropdownPicker(selection: Binding(
            get: { choice.connectionID },
            set: { store.setChoice(feature, AIFeatureChoice(connectionID: $0, model: "")) }),
            options: [(UUID?.none, "None")] + store.connections.map { (UUID?.some($0.id), $0.isEnabled ? $0.name : "\($0.name) (off)") },
            separatorsAfter: [0], minWidth: 200)
    }

    private var modelField: some View {
        ModelField(model: Binding(
            get: { choice.model },
            set: { store.setChoice(feature, AIFeatureChoice(connectionID: choice.connectionID, model: $0)) }),
                   suggestions: models,
                   placeholder: connection?.kind == .openAICompatible ? "Model" : "Default")
            .disabled(connection == nil)
    }
}

/// A model name: type one, or pick from the provider's list.
struct ModelField: View {
    @Binding var model: String
    let suggestions: [String]
    var placeholder = "Default"
    @State private var text = ""
    @State private var invalid = false

    var body: some View {
        HStack(spacing: 4) {
            TextField(placeholder, text: $text)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 12, design: .monospaced))
                .frame(minWidth: 160)
                .onSubmit {
                    let name = text.trimmingCharacters(in: .whitespaces)
                    invalid = !AIModelName.isValid(name)
                    if !invalid { model = name }
                }
                .help(invalid ? "Model names use letters, digits and . _ - : / @ (no spaces)." : "")
                .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(invalid ? Color.red.opacity(0.7) : .clear))
            DropdownButton(help: "Choose a model") {
                Image(systemName: "chevron.down").font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
                    .frame(width: 22, height: 22).contentShape(Rectangle())
            } menu: { dismiss in
                DropdownMenuList(entries: suggestions.map { m in
                    DropdownEntry.item(m.isEmpty ? "Default" : m, checked: m == model) { text = m; model = m }
                }, minWidth: 200, dismiss: dismiss)
            }
            .disabled(suggestions.isEmpty)
        }
        .onAppear { text = model }
        .onChange(of: model) { text = model }
    }
}

/// Settings of one connection.
private struct ConnectionDetail: View {
    let connectionID: UUID
    let onDeleted: () -> Void
    private let store = AppAI.store

    @State private var name = ""
    @State private var nameError: String?
    @State private var apiKey = ""
    @State private var hasKey = false
    @State private var keyError: String?
    @State private var baseURL = ""
    @State private var path = ""
    @State private var claude: AppAI.ClaudeStatus?
    @State private var models: [String] = []
    @State private var modelsError: String?
    @State private var testResult: String?
    @State private var testing = false
    @State private var confirmingDelete = false

    private var connection: AIConnection? { store.connection(connectionID) }

    var body: some View {
        if let c = connection {
            VStack(alignment: .leading, spacing: 16) {
                if confirmingDelete {
                    InlineConfirm(message: "Delete \u{201C}\(c.name)\u{201D}?", detail: "Features using it will have no connection.",
                                  confirmTitle: "Delete", destructive: true,
                                  onConfirm: { store.delete(c.id); AIKeychain.setKey(nil, for: c.id); onDeleted() },
                                  onCancel: { confirmingDelete = false })
                }
                header(c)
                switch c.kind {
                case .claudeCode: claudeSection(c)
                case .anthropic: keySection(c, required: true)
                case .openAICompatible: openAISection(c)
                }
                contextRow(c)
                testRow(c)
                if !c.isBuiltIn {
                    Button("Delete Connection", role: .destructive) { confirmingDelete = true }
                }
            }
            .onAppear {
                name = c.name
                baseURL = c.baseURL ?? ""
                path = c.executablePath ?? ""
                hasKey = AIKeychain.hasKey(for: c.id)
            }
        }
    }

    private func header(_ c: AIConnection) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                if c.isBuiltIn {
                    Text(c.name).font(.title2.weight(.semibold))
                } else {
                    TextField("Name", text: $name)
                        .textFieldStyle(.roundedBorder)
                        .font(.title3)
                        .frame(maxWidth: 280)
                        .onSubmit(rename)
                }
                Spacer()
                Toggle("Enabled", isOn: Binding(get: { c.isEnabled }, set: { var x = c; x.isEnabled = $0; store.update(x) }))
                    .toggleStyle(.switch)
                    .controlSize(.small)
            }
            if let nameError { Text(nameError).font(.system(size: 11)).foregroundStyle(.red) }
            Text(c.isBuiltIn ? "Built-in connection" : c.kind.title).font(.callout).foregroundStyle(.secondary)
        }
    }

    private func rename() {
        do { try store.rename(connectionID, to: name); nameError = nil }
        catch AIConfigError.nameTaken { nameError = "That name is already used." }
        catch { nameError = "Please enter a name." }
    }

    private func claudeSection(_ c: AIConnection) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            label("PROGRAM")
            HStack {
                TextField("Path to claude", text: $path)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12, design: .monospaced))
                    .onSubmit { var x = c; x.executablePath = path; store.update(x) }
                Button("Detect") { AppAI.detectClaudeCode(); path = store.connection(c.id)?.executablePath ?? path }
            }
            if !FileManager.default.isExecutableFile(atPath: path) {
                Text("Claude Code wasn\u{2019}t found. Install it, then click Detect.").font(.system(size: 11)).foregroundStyle(.orange)
            } else if let claude {
                HStack(spacing: 8) {
                    Text(claude.version ?? "Unknown version").font(.system(size: 12)).foregroundStyle(.secondary)
                    if claude.loggedIn == true {
                        Label("Signed in", systemImage: "checkmark.circle.fill").font(.system(size: 12)).foregroundStyle(.green)
                    } else {
                        Label("Not signed in", systemImage: "exclamationmark.circle").font(.system(size: 12)).foregroundStyle(.orange)
                        Button("Sign In\u{2026}") { signIn(path) }.controlSize(.small)
                    }
                }
            } else {
                ProgressView().controlSize(.small)
            }
            Text("Uses your Claude Code sign-in; no API key. AEOT runs it without tools, settings, MCP servers or saved sessions.")
                .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .task(id: path) {
            claude = nil
            // Wait until typing pauses: each check runs the program.
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled, FileManager.default.isExecutableFile(atPath: path) else { return }
            claude = await AppAI.claudeStatus(path: path)
        }
    }

    /// Opens a terminal tab that runs `claude auth login`.
    private func signIn(_ path: String) {
        guard let tabs = TabStore.lastActive else { return }
        tabs.newTab()
        tabs.window?.makeKeyAndOrderFront(nil)
        let command = "\(ShellQuote.quote(path)) auth login"
        func attempt(_ left: Int) {
            guard let session = tabs.selectedSession else { return }
            if session.atPrompt && session.mode == .input && left < 18 {
                session.runCommand(command)
            } else if left > 0 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { attempt(left - 1) }
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { attempt(20) }
    }

    private func keySection(_ c: AIConnection, required: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            label(required ? "API KEY" : "API KEY (OPTIONAL)")
            HStack {
                SecureField(hasKey ? "Saved in Keychain \u{2014} enter a new key to replace it" : "Paste the API key", text: $apiKey)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(saveKey)
                Button("Save", action: saveKey).disabled(apiKey.isEmpty)
                if hasKey {
                    Button("Remove") {
                        keyError = AIKeychain.setKey(nil, for: c.id) ? nil : "Couldn\u{2019}t remove the key from the Keychain."
                        hasKey = AIKeychain.hasKey(for: c.id)
                    }
                }
            }
            if let keyError {
                Text(keyError).font(.system(size: 11)).foregroundStyle(.red)
            } else {
                Text(hasKey ? "Stored in your Keychain, not in AEOT\u{2019}s files." : "Stored in your Keychain when saved.")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
            }
        }
    }

    private func saveKey() {
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return }
        if AIKeychain.setKey(key, for: connectionID) {
            keyError = nil
            apiKey = ""
        } else {
            keyError = "Couldn\u{2019}t save the key to the Keychain. Check that your login keychain is unlocked, then try again."
        }
        hasKey = AIKeychain.hasKey(for: connectionID)
    }

    private func openAISection(_ c: AIConnection) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                label("SERVER")
                HStack {
                    DropdownButton(help: "Fill in a known server") {
                        HStack(spacing: 5) {
                            Text("Preset").font(.system(size: 12))
                            Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold)).foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 8)
                        .frame(minHeight: 24)
                        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.primary.opacity(0.08)))
                    } menu: { dismiss in
                        DropdownMenuList(entries: OpenAIPreset.all.map { p in
                            DropdownEntry.item(p.name, checked: (store.connection(c.id)?.baseURL ?? "") == p.baseURL && !p.baseURL.isEmpty) {
                                baseURL = p.baseURL
                                var x = store.connection(c.id) ?? c
                                x.baseURL = p.baseURL
                                x.contextChars = p.contextChars
                                store.update(x)
                            }
                        }, minWidth: 200, dismiss: dismiss)
                    }
                    TextField("Base URL, e.g. https://api.openai.com/v1", text: $baseURL)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12, design: .monospaced))
                        .onSubmit { var x = c; x.baseURL = baseURL.trimmingCharacters(in: .whitespaces); store.update(x) }
                }
            }
            keySection(c, required: false)
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Button("Load Models") {
                        Task {
                            do { models = try await AppAI.models(for: store.connection(c.id) ?? c); modelsError = nil }
                            catch { modelsError = error.localizedDescription }
                        }
                    }
                    if !models.isEmpty { Text("\(models.count) models available").font(.system(size: 11)).foregroundStyle(.secondary) }
                }
                if let modelsError { Text(modelsError).font(.system(size: 11)).foregroundStyle(.red) }
            }
        }
    }

    private func contextRow(_ c: AIConnection) -> some View {
        HStack {
            label("CONTEXT SIZE")
            Spacer()
            TextField("", value: Binding(get: { c.contextChars },
                                         set: { var x = c; x.contextChars = max(2_000, $0); store.update(x) }),
                      format: .number)
                .textFieldStyle(.roundedBorder)
                .frame(width: 90)
            Text("characters").font(.system(size: 11)).foregroundStyle(.secondary)
        }
    }

    private func testRow(_ c: AIConnection) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Button(testing ? "Testing\u{2026}" : "Test") { test(c) }.disabled(testing)
                if let testResult { Text(testResult).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(3) }
            }
        }
    }

    /// Sends one tiny prompt with the model a feature uses (or the provider default).
    private func test(_ c: AIConnection) {
        testing = true
        testResult = nil
        let model = AIFeature.allCases.map(store.choice).first { $0.connectionID == c.id }?.model
            ?? (c.kind == .openAICompatible ? models.first ?? "" : "")
        let request = AIRequest(system: "You are a connection test.", messages: [AIMessage(role: .user, text: "Reply with exactly: ok")])
        Task {
            var text = ""
            do {
                for try await t in AppAI.stream(request, connection: store.connection(c.id) ?? c, model: model) { text += t }
                testResult = "Works \u{2014} answered \u{201C}\(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(40))\u{201D}."
            } catch {
                testResult = "Failed: \(error.localizedDescription)"
            }
            testing = false
        }
    }

    private func label(_ text: String) -> some View {
        Text(text).font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
    }
}
