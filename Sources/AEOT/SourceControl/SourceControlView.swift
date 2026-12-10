import AEOTCore
import SwiftUI

/// Inspector page: git changes of the tab's folder, staging, commit and sync.
struct SourceControlView: View {
    let session: TerminalSession
    @Bindable var model: SourceControlModel

    var body: some View {
        Group {
            if !model.gitAvailable {
                message("Git isn\u{2019}t available", "Install the Xcode Command Line Tools (xcode-select --install) or Homebrew git.")
            } else if model.isRepository == false {
                message("Not a Git Repository", "The folder of this tab isn\u{2019}t inside a git repository.")
            } else if let status = model.status {
                content(status)
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .onAppear { model.refresh() }
        .onChange(of: session.currentDirectory) { model.refresh() }
    }

    private func content(_ status: GitStatus) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                header(status)
                if let pending = model.pendingDiscard {
                    InlineConfirm(message: pending.count == 1
                                    ? "Discard changes in \u{201C}\((pending[0].path as NSString).lastPathComponent)\u{201D}?"
                                    : "Discard changes in \(pending.count) files?",
                                  detail: pending.contains { $0.code == "?" } ? "Untracked files will be deleted. This can\u{2019}t be undone." : "This can\u{2019}t be undone.",
                                  confirmTitle: "Discard", destructive: true,
                                  onConfirm: { model.confirmDiscard() }, onCancel: { model.pendingDiscard = nil })
                }
                commitBox(status)
                if let error = model.lastError, !error.isEmpty {
                    Text(error)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.red)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if status.isClean {
                    Text("No changes.").font(.callout).foregroundStyle(.secondary)
                }
                group("Staged Changes", status.staged, staged: true) {
                    Button("Unstage All") { model.unstageAll() }
                }
                group("Changes", status.unstaged, staged: false) {
                    Button("Discard All") { model.discard(status.unstaged) }
                    Button("Stage All") { model.stage(status.unstaged.map(\.path)) }
                }
                group("Untracked", status.untracked, staged: false) {
                    Button("Stage All") { model.stage(status.untracked.map(\.path)) }
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .disabled(model.isBusy)
    }

    // MARK: Header & sync

    private func header(_ status: GitStatus) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "arrow.triangle.branch").foregroundStyle(.secondary)
                Text(status.branch ?? String((status.headOID ?? "detached").prefix(7)))
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer()
                Button { model.refresh() } label: { Image(systemName: "arrow.clockwise") }
                    .buttonStyle(.borderless).hoverHighlight()
                    .help("Refresh")
            }
            HStack(spacing: 6) {
                if status.upstream != nil {
                    Text("\u{2191}\(status.ahead) \u{2193}\(status.behind)")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .help("Commits ahead of / behind \(status.upstream ?? "")")
                } else {
                    Text("No upstream").font(.system(size: 11)).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Fetch") { model.fetch() }
                Button("Pull") { model.pull() }
                Button(status.upstream == nil ? "Publish" : "Push") { model.push() }
            }
            .controlSize(.small)
            .disabled(!session.atPrompt)
        }
    }

    // MARK: Commit

    private func commitBox(_ status: GitStatus) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 6) {
                TextField("Commit message", text: $model.commitMessage, axis: .vertical)
                    .textFieldStyle(.roundedBorder)
                    .lineLimit(1...6)
                    .font(.system(size: 12))
                    .disabled(model.isGenerating)
                if model.isGenerating {
                    ProgressView().controlSize(.small)
                    Button { model.stopGenerating() } label: { Image(systemName: "stop.circle") }
                        .buttonStyle(.borderless).hoverHighlight()
                        .help("Stop")
                } else {
                    Button {
                        if !model.generateCommitMessage() {
                            AppPanel.openSettings(.ai)
                        }
                    } label: { Image(systemName: "sparkles") }
                    .buttonStyle(.borderless).hoverHighlight()
                    .help(AppAI.ready(.commitMessage) == nil ? "Set up AI in Settings \u{2192} AI"
                          : "Write a commit message with AI (from the staged changes)")
                }
            }
            if let error = model.generateError {
                Text(error).font(.system(size: 11)).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Toggle("Amend", isOn: $model.amend).toggleStyle(.checkbox).controlSize(.small)
                Spacer()
                Button("Commit") { model.commit() }
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(!(model.amend || (!status.staged.isEmpty && !model.commitMessage.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)))
                    .help(status.staged.isEmpty ? "Stage changes first" : "Commit staged changes (\u{2318}\u{21A9})")
            }
            .controlSize(.small)
        }
    }

    // MARK: File groups

    @ViewBuilder
    private func group<Buttons: View>(_ title: String, _ changes: [GitFileChange], staged: Bool,
                                      @ViewBuilder buttons: () -> Buttons) -> some View {
        if !changes.isEmpty {
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text("\(title.uppercased())  \(changes.count)")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    buttons().buttonStyle(.borderless).hoverHighlight().controlSize(.mini).font(.system(size: 10))
                }
                ForEach(changes) { change in
                    FileRow(change: change, staged: staged, model: model)
                }
            }
        }
    }

    private func message(_ title: String, _ detail: String) -> some View {
        VStack(spacing: 6) {
            Text(title).font(.headline)
            Text(detail).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// One changed file with status letter and hover actions.
private struct FileRow: View {
    let change: GitFileChange
    let staged: Bool
    let model: SourceControlModel
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 6) {
            Text(change.code)
                .font(.system(size: 10, weight: .bold, design: .monospaced))
                .foregroundStyle(color)
                .frame(width: 12)
            Text((change.path as NSString).lastPathComponent)
                .font(.system(size: 12))
                .lineLimit(1)
            let dir = (change.path as NSString).deletingLastPathComponent
            if !dir.isEmpty {
                Text(dir).font(.system(size: 10)).foregroundStyle(.tertiary).lineLimit(1).truncationMode(.head)
            }
            Spacer(minLength: 4)
            if hovering {
                if staged {
                    icon("minus", "Unstage") { model.unstage([change.path]) }
                } else {
                    icon("arrow.uturn.backward", change.code == "?" ? "Delete" : "Discard changes") { model.discard([change]) }
                    icon("plus", "Stage") { model.stage([change.path]) }
                }
            }
        }
        .padding(.vertical, 3)
        .padding(.horizontal, 4)
        .background(RoundedRectangle(cornerRadius: 4).fill(hovering ? Color.primary.opacity(0.06) : .clear))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .help(change.originalPath.map { "\($0) \u{2192} \(change.path)" } ?? change.path)
        .contextMenu {
            if change.code != "?" { Button("Show Diff") { model.showDiff(change, staged: staged) } }
            if staged {
                Button("Unstage") { model.unstage([change.path]) }
            } else {
                Button("Stage") { model.stage([change.path]) }
                Button(change.code == "?" ? "Delete File…" : "Discard Changes…", role: .destructive) { model.discard([change]) }
            }
        }
    }

    private var color: Color {
        switch change.code {
        case "A", "?": .green
        case "D": .red
        case "R", "C": .blue
        case "U": .purple
        default: .orange
        }
    }

    private func icon(_ name: String, _ help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: name).font(.system(size: 10, weight: .semibold)) }
            .buttonStyle(.borderless).hoverHighlight()
            .help(help)
    }
}
