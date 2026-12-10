import AEOTCore
import SwiftUI

/// Settings in the window's right panel: a row of page icons, the page's name, the page.
struct SettingsPanel: View {
    @Bindable var settings: SettingsStore
    @AppStorage(SettingsPage.storageKey) private var pageRaw = SettingsPage.preferences.rawValue

    private var page: SettingsPage { SettingsPage(rawValue: pageRaw) ?? .preferences }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingsPageBar(selection: $pageRaw)
                .zIndex(1)  // the hovered icon's name hangs over the page below
            Divider()
            Text(page.title)
                .font(.system(size: 15, weight: .semibold))
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 4)
            Group {
                switch page {
                case .preferences: appearance
                case .workspaces: WorkspacesSettingsView()
                case .environments: EnvironmentsSettingsView(kind: .environment)
                case .aliases: EnvironmentsSettingsView(kind: .alias)
                case .ai: AISettingsView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .buttonStyle(HoverDefaultButtonStyle())
    }

    private var appearance: some View {
        Form {
            Section {
                Picker("Theme", selection: $settings.theme) {
                    ForEach(ThemeChoice.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                LabeledContent {
                    HStack(spacing: 8) {
                        DropdownPicker(selection: $settings.background,
                                       options: BackgroundStyle.allCases.map { ($0, $0.title) }, minWidth: 150)
                        if settings.background == .custom {
                            ColorPicker("", selection: customColor, supportsOpacity: false).labelsHidden()
                        }
                    }
                } label: {
                    Text("Background")
                    Text("Window colour in the dark theme")
                }
            }
            Section {
                LabeledContent {
                    HStack(spacing: 10) {
                        Slider(value: $settings.transparency, in: 0...SettingsStore.maxTransparency)
                            .frame(width: 160)
                        Text("\(Int((settings.transparency * 100).rounded()))%")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .frame(width: 38, alignment: .trailing)
                    }
                } label: {
                    Text("Window transparency")
                    Text("Applies to the whole window")
                }
                Toggle(isOn: $settings.blurEnabled) {
                    Text("Background blur")
                    Text("Blur what is behind the window")
                }
                Picker(selection: $settings.blurStyle) {
                    ForEach(BlurStyle.allCases) { Text($0.title).tag($0) }
                } label: {
                    Text("Blur style")
                    Text("Dark keeps the window deep and dim, like Warp")
                }
                .pickerStyle(.segmented)
                .disabled(!settings.blurEnabled)
            }
            Section("Session") {
                Toggle(isOn: $autosaveWorkspace) {
                    Text("Autosave the open workspace")
                    Text("Changes to its tabs are saved automatically (no \u{2318}S needed)")
                }
                Toggle(isOn: $notifyLongCommands) {
                    Text("Notify when a long command finishes")
                    Text("Commands over 10 s, when you\u{2019}re not looking at their tab")
                }
                Toggle(isOn: $reopenLastTabs) {
                    Text("Reopen last tabs at launch")
                    Text("Tabs come back with their output; programs that were running don\u{2019}t restart")
                }
            }
            Section {
                LabeledContent {
                    Text(Self.versionText).textSelection(.enabled).foregroundStyle(.secondary)
                } label: {
                    Text("AEOT")
                    Text("All Eyes On Terminal")
                }
            }
        }
        .formStyle(.grouped)
    }

    @AppStorage(AppWorkspaces.autosaveKey) private var autosaveWorkspace = true
    @AppStorage(AppSession.reopenKey) private var reopenLastTabs = true
    @AppStorage(CommandNotifier.enabledKey) private var notifyLongCommands = true

    /// "0.1.0 (build 142 · d088f64)" from the app's Info.plist (set by scripts/bundle.sh).
    static var versionText: String {
        let info = Bundle.main.infoDictionary ?? [:]
        let version = info["CFBundleShortVersionString"] as? String ?? "?"
        var build = "build \(info["CFBundleVersion"] as? String ?? "?")"
        if let commit = info["AEOTCommit"] as? String { build += " \u{00B7} \(commit)" }
        return "\(version) (\(build))"
    }

    /// The custom background as a SwiftUI colour (stored as 0xRRGGBB).
    private var customColor: Binding<Color> {
        Binding(
            get: { Color(nsColor: NSColor(hex: settings.customBackgroundHex)) },
            set: { color in
                guard let c = NSColor(color).usingColorSpace(.sRGB) else { return }
                let r = UInt32((c.redComponent * 255).rounded()), g = UInt32((c.greenComponent * 255).rounded())
                let b = UInt32((c.blueComponent * 255).rounded())
                settings.customBackgroundHex = (r << 16) | (g << 8) | b
            })
    }
}

/// The Settings pages as icons, like the Tab Panel's bar (no reordering, no overflow menu).
/// Hovering an icon shows its name.
private struct SettingsPageBar: View {
    @Binding var selection: String
    @State private var hovered: String?
    @State private var tooltip: String?

    var body: some View {
        HStack(spacing: 2) {
            ForEach(SettingsPage.allCases) { page in
                let selected = page.rawValue == selection
                Button { selection = page.rawValue } label: {
                    Image(systemName: page.icon)
                        .font(.system(size: 13, weight: selected ? .semibold : .regular))
                        .foregroundStyle(selected ? Color.accentColor : .secondary)
                        .frame(maxWidth: .infinity, minHeight: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.hoverPlain)
                .onHover { inside in hover(inside ? page.rawValue : nil) }
                .overlay(alignment: .bottom) {
                    if tooltip == page.rawValue {
                        Color.clear.frame(height: 0).overlay(alignment: .top) {
                            TabNameTip(text: page.title).padding(.top, 4)
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 8)
        .frame(height: PaneHeader.height)
    }

    /// Same timing as the Tab Panel's icons: after a short rest, at once when moving along.
    private func hover(_ raw: String?) {
        hovered = raw
        guard let raw else { tooltip = nil; return }
        if tooltip != nil { tooltip = raw; return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            if hovered == raw { tooltip = raw }
        }
    }
}
