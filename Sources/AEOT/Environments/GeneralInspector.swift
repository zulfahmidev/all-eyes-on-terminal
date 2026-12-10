import AppKit
import AEOTCore
import SwiftUI

/// Inspector → General: the tab's name and an overview of what it is running where.
struct GeneralInspector: View {
    @Bindable var session: TerminalSession
    @Binding var tabRaw: String

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            group("TAB") {
                TextField("Name", text: nameBinding, prompt: Text(session.folderTitle))
                    .textFieldStyle(.roundedBorder)
                Text("Leave empty to use the folder name.").font(.caption).foregroundStyle(.secondary)
            }

            group("FOLDER") {
                Text(session.displayPath.isEmpty ? "~" : session.displayPath)
                    .font(.system(size: 11, design: .monospaced))
                    .textSelection(.enabled)
                    .lineLimit(3)
                HStack(spacing: 8) {
                    Button("Open in Finder") {
                        // Reveal, never "open": opening a folder named *.app would launch it.
                        if let dir = session.currentDirectory { NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: dir) }
                    }
                    Button("Copy Path") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(session.currentDirectory ?? "", forType: .string)
                    }
                }
                .controlSize(.small)
            }

            if let branch = session.branch {
                group("REPOSITORY") {
                    row("arrow.triangle.branch", branch)
                    if let status = session.sourceControl.status {
                        row("pencil.and.list.clipboard", changesSummary(status))
                        if status.upstream != nil { row("arrow.up.arrow.down", "\u{2191}\(status.ahead) \u{2193}\(status.behind) vs \(status.upstream ?? "")") }
                    }
                    Button("Open Source Control") { tabRaw = InspectorTab.sourceControl.rawValue }
                        .controlSize(.small)
                }
            }

            group("RUNTIME") {
                row("terminal", session.shellPID.map { "\(session.shellName) (pid \($0))" } ?? session.shellName)
                if session.isNodeProject, let node = session.nodeVersion { row("hexagon", "node \(node)") }
            }

            group("STATUS") {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    if let since = session.runningSince {
                        row("play.circle", "Running \(session.runningCommand.map { "\u{201C}\($0)\u{201D}" } ?? "a command") for \(Self.elapsed(context.date.timeIntervalSince(since)))")
                    } else {
                        row("checkmark.circle", "Idle at the prompt")
                    }
                }
                Button("Clear Blocks") { session.clearBlocks() }.controlSize(.small)
            }

            group("ENVIRONMENT & ALIASES") {
                summaryButton("list.bullet.rectangle", summary(session.environment, session.inheritedEnvironment, noun: "variable"), tab: .environment)
                summaryButton("text.word.spacing", summary(session.aliases, session.inheritedAliases, noun: "alias"), tab: .aliases)
            }
        }
    }

    private static func elapsed(_ seconds: TimeInterval) -> String {
        seconds < 60 ? "\(Int(seconds))s" : DurationFormat.string(seconds)
    }

    private var nameBinding: Binding<String> {
        Binding(get: { session.customName ?? "" },
                set: { session.customName = $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 })
    }

    private func changesSummary(_ s: GitStatus) -> String {
        if s.isClean { return "No changes" }
        var parts: [String] = []
        if !s.staged.isEmpty { parts.append("\(s.staged.count) staged") }
        if !s.unstaged.isEmpty { parts.append("\(s.unstaged.count) changed") }
        if !s.untracked.isEmpty { parts.append("\(s.untracked.count) untracked") }
        return parts.joined(separator: " \u{00B7} ")
    }

    private func summary(_ tab: TabEnvironment, _ inherited: EnvironmentSet?, noun: String) -> String {
        let count = tab.resolved(global: inherited).count
        let items = count == 1 ? "1 \(noun)" : "\(count) \(noun == "alias" ? "aliases" : noun + "s")"
        return inherited.map { "\(items) \u{00B7} inherits \($0.name)" } ?? items
    }

    private func summaryButton(_ icon: String, _ text: String, tab: InspectorTab) -> some View {
        Button { tabRaw = tab.rawValue } label: {
            HStack(spacing: 6) {
                Image(systemName: icon).frame(width: 16).foregroundStyle(.secondary)
                Text(text).font(.system(size: 12))
                Spacer()
                Image(systemName: "chevron.right").font(.system(size: 9)).foregroundStyle(.tertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.hoverPlain)
    }

    private func row(_ icon: String, _ text: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon).frame(width: 16).foregroundStyle(.secondary)
            Text(text).font(.system(size: 12)).lineLimit(2).truncationMode(.middle).textSelection(.enabled)
        }
    }

    private func group<Content: View>(_ title: String, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
            content()
        }
    }
}
