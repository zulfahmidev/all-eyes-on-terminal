import AEOTCore
import SwiftUI

/// Settings → Workspaces: saved workspaces with New / Duplicate / Rename / Delete / Open.
struct WorkspacesSettingsView: View {
    private let store = AppWorkspaces.store
    @State private var selection: UUID?
    @State private var creating = false
    @State private var renaming = false
    @State private var confirmingDelete = false
    /// Saved output per workspace (file sizes, read off the main thread when shown).
    @State private var sizes: [UUID: Int64] = [:]
    @Environment(\.openWindow) private var openWindow

    private var selected: Workspace? { selection.flatMap(store.workspace) }

    var body: some View {
        Group {
            if let ws = selected {
                detail(ws).onExitCommand { open(nil) }
            } else {
                list
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .task(id: store.workspaces.map { $0.tabs.compactMap(\.logID) }) {
            // Open tabs keep writing output: refresh now and then while the page is shown.
            while !Task.isCancelled {
                await loadSizes()
                try? await Task.sleep(for: .seconds(10))
            }
        }
        #if DEBUG
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("aeot.debug.settingsOpenFirst"))) { _ in
            open(store.workspaces.first?.id)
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

    /// Shows a workspace's page (nil: back to the list), with no half-finished form open.
    private func open(_ id: UUID?) {
        renaming = false
        confirmingDelete = false
        selection = id
    }

    // MARK: List (full width; click a workspace to open its page)

    private var list: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                SettingsHeaderRow {
                    Text("Saved sets of tabs. Open one to bring its tabs back.")
                        .font(.callout).foregroundStyle(.secondary)
                } buttons: {
                    Button("Save Current Tabs\u{2026}") { creating = true }
                        .disabled(TabStore.lastActive == nil || creating)
                        .help("Save the tabs of the current window as a new workspace")
                }
                if creating {
                    InlineNameField(placeholder: "Workspace name", confirmTitle: "Save",
                                    onCommit: { name in createNew(name) }, onCancel: { creating = false })
                }
                if store.workspaces.isEmpty && !creating {
                    SettingsEmptyList(icon: "square.stack.3d.up", title: "No Saved Workspaces",
                                      detail: "Save the tabs of a window with \u{21E7}\u{2318}S, or with Save Current Tabs above.")
                } else {
                    SettingsRowGroup {
                        ForEach(store.workspaces) { ws in
                            SettingsRow(icon: "square.stack.3d.up", title: ws.name, subtitle: subtitle(ws), action: { open(ws.id) }) {
                                Button("Open") { AppWorkspaces.open(ws, openWindow: openWindow) }
                                    .controlSize(.small)
                            }
                            .contextMenu { actions(for: ws) }
                            if ws.id != store.workspaces.last?.id { Divider().padding(.leading, 40) }
                        }
                    }
                }
            }
            .padding(20)
        }
    }

    // MARK: Detail (full width)

    private func detail(_ ws: Workspace) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            SettingsBackButton(title: "Workspaces") { open(nil) }
            if renaming {
                InlineNameField(placeholder: "Workspace name", initial: ws.name, confirmTitle: "Rename",
                                onCommit: { name in
                                    let error = AppWorkspaces.rename(ws, to: name)
                                    if error == nil { renaming = false }
                                    return error
                                },
                                onCancel: { renaming = false })
            } else {
                SettingsHeaderRow {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(ws.name).font(.title2.weight(.semibold))
                        Text(subtitle(ws)).font(.callout).foregroundStyle(.secondary)
                    }
                } buttons: {
                    Button("Rename") { renaming = true }
                    Button("Duplicate") { duplicate(ws) }
                    Button("Delete", role: .destructive) { confirmingDelete = true }
                    Button("Open") { AppWorkspaces.open(ws, openWindow: openWindow) }
                        .buttonStyle(.borderedProminent).pointerOnHover()
                }
            }
            if confirmingDelete {
                InlineConfirm(message: "Delete \u{201C}\(ws.name)\u{201D}?",
                              detail: "The saved tabs will be removed. Open windows are not affected.",
                              confirmTitle: "Delete", destructive: true,
                              onConfirm: { delete(ws) }, onCancel: { confirmingDelete = false })
            }
            Text("TABS")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.secondary)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(ws.tabs.enumerated()), id: \.offset) { index, tab in
                        HStack(spacing: 8) {
                            Image(systemName: "folder").foregroundStyle(.secondary)
                            if let name = tab.name, !name.isEmpty {
                                Text(name).font(.system(size: 12, weight: .medium))
                            }
                            Text(TabTitle.displayPath(tab.directory, home: NSHomeDirectory()))
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundStyle(tab.name?.isEmpty == false ? .secondary : .primary)
                                .lineLimit(1)
                                .truncationMode(.head)
                            Spacer()
                            if index == ws.selectedIndex {
                                Text("Selected").font(.system(size: 10)).foregroundStyle(.secondary)
                            }
                        }
                        .padding(.vertical, 7)
                        .padding(.horizontal, 10)
                        if index < ws.tabs.count - 1 { Divider() }
                    }
                }
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.04)))
            }
        }
        .padding(20)
    }

    @ViewBuilder
    private func actions(for ws: Workspace) -> some View {
        Button("Open") { AppWorkspaces.open(ws, openWindow: openWindow) }
        Button("Duplicate") { duplicate(ws) }
        Button("Rename") { open(ws.id); renaming = true }
        Divider()
        Button("Delete", role: .destructive) { open(ws.id); confirmingDelete = true }
    }

    // MARK: Actions

    private func createNew(_ name: String) -> String? {
        guard let tabs = TabStore.lastActive else { return "Open a terminal window first." }
        if let error = AppWorkspaces.saveAs(tabs, name: name) { return error }
        creating = false
        open(tabs.workspaceID)
        return nil
    }

    private func duplicate(_ ws: Workspace) {
        if let copy = AppWorkspaces.duplicate(ws) { open(copy.id) }
    }

    private func delete(_ ws: Workspace) {
        AppWorkspaces.delete(ws)
        open(nil)
    }

    private func subtitle(_ ws: Workspace) -> String {
        let tabs = ws.tabs.count == 1 ? "1 tab" : "\(ws.tabs.count) tabs"
        let now = Date()
        let edited = now.timeIntervalSince(ws.updatedAt) < 60
            ? "just now"
            : Self.relative.localizedString(for: ws.updatedAt, relativeTo: now)
        let size = sizes[ws.id].flatMap(OutputSize.label(bytes:)).map { " · \($0)" } ?? ""
        return "\(tabs)\(size) · edited \(edited)"
    }

    /// Sums each workspace's log folders (file attributes only; nothing is read).
    private func loadSizes() async {
        let logs = AppTabLogs.store
        let ids = store.workspaces.map { ($0.id, $0.tabs.compactMap(\.logID)) }
        let result = await withCheckedContinuation { (done: CheckedContinuation<[UUID: Int64], Never>) in
            AppTabLogs.queue.async {
                done.resume(returning: Dictionary(uniqueKeysWithValues: ids.map { ($0.0, logs.size(of: $0.1)) }))
            }
        }
        sizes = result
    }

    private static let relative: RelativeDateTimeFormatter = {
        let f = RelativeDateTimeFormatter()
        f.locale = Locale(identifier: "en_US")
        f.unitsStyle = .full
        return f
    }()
}
