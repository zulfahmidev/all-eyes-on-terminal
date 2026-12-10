import AEOTCore
import SwiftUI

/// Inspector page: compare the current branch with another one, cherry-pick / merge /
/// revert, and recent history.
struct GraphView: View {
    let session: TerminalSession
    @Bindable var model: GraphModel
    @State private var showHistory = false

    var body: some View {
        Group {
            if GitRunner.gitPath == nil {
                note("Git isn\u{2019}t available", "Install the Xcode Command Line Tools or Homebrew git.")
            } else if model.isRepository == false {
                note("Not a Git Repository", "The folder of this tab isn\u{2019}t inside a git repository.")
            } else {
                content
            }
        }
        .onAppear { session.graphVisible = true; model.refresh() }
        .onDisappear { session.graphVisible = false }
        .onChange(of: session.currentDirectory) { model.refresh() }
        .onChange(of: session.branch) { model.refresh() }
    }

    private var content: some View {
        ScrollView {
            // Lazy and flat (sections and rows are direct children): only the rows on screen
            // are built — a big repo lists hundreds of commits.
            LazyVStack(alignment: .leading, spacing: 0) {
                comparePicker
                if let pending = model.pending {
                    InlineConfirm(message: pending.message, detail: pending.detail, confirmTitle: pending.title,
                                  destructive: pending.destructive,
                                  onConfirm: { model.confirmPending() }, onCancel: { model.pending = nil })
                        .padding(.top, 14)
                }
                if let op = model.operation { operationBanner(op).padding(.top, 14) }
                if let other = model.compareBranch {
                    section(icon: "arrow.down", title: "Only in \(other)", count: model.onlyInOther.count,
                            empty: "Nothing new in \(other).") {
                        if !model.selected.isEmpty {
                            Button("Cherry-pick \(model.selected.count)") { model.cherryPickSelected() }
                        }
                        Button("Merge") { model.mergeCompareBranch() }.disabled(model.onlyInOther.isEmpty)
                    } rows: {
                        ForEach(model.onlyInOther) { commit in
                            CommitRow(commit: commit, selectable: !commit.isMerge,
                                      isSelected: Binding(get: { model.selected.contains(commit.hash) },
                                                          set: { if $0 { model.selected.insert(commit.hash) } else { model.selected.remove(commit.hash) } }),
                                      actions: [
                                        .item("Cherry-pick", icon: "arrow.down.to.line", enabled: !commit.isMerge) { model.cherryPick([commit.hash]) },
                                        .item("Show", icon: "eye") { model.show(commit) },
                                      ])
                        }
                    }
                    section(icon: "arrow.up", title: "Only in \(model.currentBranch ?? "current")", count: model.onlyInCurrent.count,
                            empty: "No commits that \(other) doesn\u{2019}t have.") {
                        EmptyView()
                    } rows: {
                        ForEach(model.onlyInCurrent) { commit in
                            CommitRow(commit: commit, actions: [
                                .item("Revert", icon: "arrow.uturn.backward") { model.revert(commit) },
                                .item("Show", icon: "eye") { model.show(commit) },
                            ])
                        }
                    }
                } else if !model.isLoading {
                    Text("No other branches to compare with.").font(.callout).foregroundStyle(.secondary).padding(.top, 14)
                }
                historyHeader
                if showHistory { historyRows }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .disabled(!session.atPrompt)
    }

    // MARK: Pieces

    private var comparePicker: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text("Compare").font(.system(size: 12)).foregroundStyle(.secondary)
                ChipButton(icon: "arrow.triangle.branch", text: model.compareBranch ?? "Choose branch", maxWidth: 200,
                           truncation: .middle, help: "Branch to compare with") { dismiss in
                    PickerList(placeholder: "Search branches",
                               items: model.branches.filter { $0 != model.currentBranch }.map { name in
                                   PickerItem(id: name, label: name, icon: name.hasPrefix("origin/") || name.hasPrefix("upstream/") ? "cloud" : nil,
                                              isCurrent: name == model.compareBranch) { model.compareBranch = name }
                               },
                               emptyText: "No other branches", dismiss: dismiss)
                }
                Spacer()
                if model.isLoading { ProgressView().controlSize(.mini) }
                Button { model.refresh() } label: { Image(systemName: "arrow.clockwise") }
                    .buttonStyle(.borderless).hoverHighlight().help("Refresh")
            }
            Text("with current branch \(model.currentBranch ?? "–")")
                .font(.system(size: 11)).foregroundStyle(.secondary)
        }
    }

    private func operationBanner(_ op: GitOperation) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("\(op.title) in progress", systemImage: "exclamationmark.triangle.fill")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.orange)
            Text("Resolve conflicts (see Source Control), stage the files, then continue.")
                .font(.system(size: 11)).foregroundStyle(.secondary)
            HStack {
                Button("Continue") { model.continueOperation() }
                Button("Abort", role: .destructive) { model.abortOperation() }
            }
            .controlSize(.small)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.orange.opacity(0.12)))
    }

    private func section<Buttons: View, Rows: View>(icon: String, title: String, count: Int, empty: String,
                                                    @ViewBuilder buttons: () -> Buttons,
                                                    @ViewBuilder rows: () -> Rows) -> some View {
        Group {
            HStack(spacing: 4) {
                Image(systemName: icon).font(.system(size: 9, weight: .bold))
                Text("\(title.uppercased())  \(count)")
                    .font(.system(size: 10, weight: .semibold))
                    .lineLimit(1).truncationMode(.middle)
                Spacer()
                buttons().buttonStyle(.borderless).hoverHighlight().controlSize(.mini).font(.system(size: 10))
            }
            .foregroundStyle(.secondary)
            .padding(.top, 14)
            .padding(.bottom, 4)
            if count == 0 {
                Text(empty).font(.system(size: 11)).foregroundStyle(.tertiary).padding(.vertical, 2)
            } else {
                rows()
            }
        }
    }

    private var historyHeader: some View {
        Button { withAnimation(.easeOut(duration: 0.12)) { showHistory.toggle() } } label: {
            HStack(spacing: 5) {
                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .bold))
                    .rotationEffect(.degrees(showHistory ? 90 : 0))
                Text("HISTORY  \(model.currentBranch ?? "")")
                    .font(.system(size: 10, weight: .semibold))
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .foregroundStyle(.secondary)
            .contentShape(Rectangle())
        }
        .buttonStyle(.hoverPlainNoHighlight)
        .padding(.top, 14)
        .padding(.bottom, 4)
    }

    @ViewBuilder
    private var historyRows: some View {
        ForEach(Array(model.history.enumerated()), id: \.element.id) { index, commit in
            CommitRow(commit: commit, graphLine: (top: index > 0, bottom: index < model.history.count - 1), actions: [
                .item("Revert", icon: "arrow.uturn.backward") { model.revert(commit) },
                .item("Show", icon: "eye") { model.show(commit) },
            ])
        }
    }

    private func note(_ title: String, _ detail: String) -> some View {
        VStack(spacing: 6) {
            Text(title).font(.headline)
            Text(detail).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// One commit: optional checkbox, graph dot (merge = diamond), short hash, subject, age.
private struct CommitRow: View {
    let commit: GitCommit
    var selectable = false
    var isSelected: Binding<Bool>? = nil
    var graphLine: (top: Bool, bottom: Bool)? = nil
    /// Shown in the ⋮ menu that appears on hover.
    var actions: [DropdownEntry] = []
    @State private var hovering = false
    @State private var menuOpen = false

    var body: some View {
        HStack(spacing: 6) {
            if let isSelected {
                // Drawn in SwiftUI: an AppKit checkbox per row costs far more memory.
                Button { isSelected.wrappedValue.toggle() } label: {
                    Image(systemName: isSelected.wrappedValue ? "checkmark.square.fill" : "square")
                        .font(.system(size: 12))
                        .foregroundStyle(isSelected.wrappedValue ? Color.primary : .secondary)
                        .frame(width: 16, height: 16)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.hoverPlainNoHighlight)
                .disabled(!selectable)
                .help(selectable ? "Select for cherry-pick" : "Merge commits can\u{2019}t be cherry-picked")
            }
            dot
            Text(commit.shortHash)
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(.secondary)
            Text(commit.subject)
                .font(.system(size: 12))
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 4)
            if (hovering || menuOpen) && !actions.isEmpty {
                DropdownButton(help: "Commit actions", onOpenChange: { menuOpen = $0 }) {
                    VStack(spacing: 2) {
                        ForEach(0..<3, id: \.self) { _ in Circle().frame(width: 2.5, height: 2.5) }
                    }
                    .foregroundStyle(.secondary)
                    .frame(width: 22, height: 20)
                    .contentShape(Rectangle())
                } menu: { dismiss in
                    DropdownMenuList(entries: actions, minWidth: 150, dismiss: dismiss)
                }
            } else {
                Text(Self.age(commit.date))
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)
                    .frame(minWidth: 22, alignment: .trailing)
            }
        }
        .frame(minHeight: 22)
        .padding(.horizontal, 4)
        .background(RoundedRectangle(cornerRadius: 5, style: .continuous)
            .fill(hovering || menuOpen ? Color.primary.opacity(0.06) : .clear))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .help("\(commit.subject)\n\(commit.author) \u{2022} \(commit.date.formatted(date: .abbreviated, time: .shortened))\n\(commit.hash)")
    }

    private var dot: some View {
        ZStack {
            if let line = graphLine {
                VStack(spacing: 0) {
                    Rectangle().fill(line.top ? Color.secondary.opacity(0.5) : .clear).frame(width: 1.5)
                    Rectangle().fill(line.bottom ? Color.secondary.opacity(0.5) : .clear).frame(width: 1.5)
                }
            }
            if commit.isMerge {
                Image(systemName: "diamond.fill").font(.system(size: 8)).foregroundStyle(.purple)
            } else {
                Circle().fill(Color.accentColor).frame(width: 7, height: 7)
            }
        }
        .frame(width: 12, height: 22)
    }

    private static func age(_ date: Date) -> String {
        let s = Date().timeIntervalSince(date)
        switch s {
        case ..<60: return "now"
        case ..<3600: return "\(Int(s / 60))m"
        case ..<86400: return "\(Int(s / 3600))h"
        case ..<(86400 * 30): return "\(Int(s / 86400))d"
        case ..<(86400 * 365): return "\(Int(s / (86400 * 30)))mo"
        default: return "\(Int(s / (86400 * 365)))y"
        }
    }
}
