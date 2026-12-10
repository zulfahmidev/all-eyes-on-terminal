import AppKit
import AEOTCore
import Observation

/// Branch comparison for the Graph inspector page: what the other branch has that the
/// current one doesn't (cherry-pick / merge) and vice versa, plus recent history.
@MainActor
@Observable
final class GraphModel {
    private(set) var currentBranch: String?
    private(set) var branches: [String] = []
    var compareBranch: String? { didSet { if compareBranch != oldValue { refresh() } } }
    private(set) var onlyInOther: [GitCommit] = []
    private(set) var onlyInCurrent: [GitCommit] = []
    private(set) var history: [GitCommit] = []
    private(set) var operation: GitOperation?
    private(set) var isRepository: Bool?
    private(set) var isLoading = false
    var selected: Set<String> = []

    /// An action waiting for the inline confirmation.
    struct PendingAction {
        var message: String
        var detail: String
        var title: String
        var destructive = false
        var perform: () -> Void
    }
    var pending: PendingAction?

    @ObservationIgnored weak var session: TerminalSession?
    @ObservationIgnored private var inFlight = false
    @ObservationIgnored private var again = false
    /// Commits listed per side, and how many the compare scan reads at most.
    nonisolated static let listLimit = 200
    nonisolated static let compareScanLimit = 4000

    func refresh() {
        guard GitRunner.gitPath != nil, let dir = session?.currentDirectory else { return }
        guard !inFlight else { again = true; return }
        inFlight = true
        again = false
        isLoading = true
        let wanted = compareBranch
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let head = GitRunner.run(["rev-parse", "--abbrev-ref", "HEAD"], in: dir)
            let isRepo = head.status == 0
            let current = head.output.trimmingCharacters(in: .whitespacesAndNewlines)
            let refs = GitRunner.run(["for-each-ref", "--format=%(refname:short)", "--sort=-committerdate", "refs/heads", "refs/remotes"], in: dir)
            let all = GitBranches.parse(refs.output).filter { !$0.hasSuffix("/HEAD") && $0 != "origin" }
            let compare = wanted.flatMap { all.contains($0) ? $0 : nil } ?? GitCompare.defaultBranch(current: current, candidates: all)
            // One pass for both sides: --cherry-pick hides commits whose change is already on
            // the other side (patch-id comparison is the expensive part, so run it once).
            var mine: [GitCommit] = [], other: [GitCommit] = []
            if let compare {
                let r = GitRunner.run(["log", "--cherry-pick", "--left-right", "--format=\(GitLogParser.markedFormat)",
                                       "-n", "\(Self.compareScanLimit)", "HEAD...\(compare)", "--"], in: dir)
                if r.status == 0 { (mine, other) = GitLogParser.parseSides(r.output, limit: Self.listLimit) }
            }
            let history = GitRunner.run(["log", "--format=\(GitLogParser.format)", "-n", "100", "HEAD", "--"], in: dir)
            let recent = history.status == 0 ? GitLogParser.parse(history.output) : []
            let operation = GitBranch.gitDirectoryURL(for: dir).flatMap(GitOperation.detect(gitDirectory:))
            DispatchQueue.main.async {
                guard let self else { return }
                self.inFlight = false
                self.isLoading = false
                self.isRepository = isRepo
                self.currentBranch = isRepo ? current : nil
                self.branches = all
                if self.compareBranch != compare { self.compareBranch = compare }
                self.onlyInOther = other
                self.onlyInCurrent = mine
                self.history = recent
                self.operation = operation
                self.selected = self.selected.intersection(other.map(\.hash))
                if self.again || self.session?.currentDirectory != dir { self.refresh() }
            }
        }
    }

    // MARK: Actions (visible commands, confirmed)

    func cherryPick(_ hashes: [String]) {
        guard !hashes.isEmpty else { return }
        let target = currentBranch ?? "the current branch"
        ask(hashes.count == 1 ? "Cherry-pick this commit onto \(target)?" : "Cherry-pick \(hashes.count) commits onto \(target)?",
            "They are applied oldest first. Conflicts appear in Source Control.", "Cherry-pick") { [weak self] in
            self?.run("git cherry-pick " + hashes.map(ShellQuote.quote).joined(separator: " "))
            self?.selected.removeAll()
        }
    }

    func cherryPickSelected() {
        cherryPick(GitCompare.cherryPickOrder(selected: selected, listedNewestFirst: onlyInOther))
    }

    func mergeCompareBranch() {
        guard let other = compareBranch else { return }
        ask("Merge \(other) into \(currentBranch ?? "the current branch")?", "Conflicts appear in Source Control.", "Merge") { [weak self] in
            self?.run("git merge --no-edit \(ShellQuote.quote(other))")
        }
    }

    func revert(_ commit: GitCommit) {
        ask("Revert \u{201C}\(commit.subject)\u{201D}?", "Creates a new commit that undoes \(commit.shortHash).", "Revert") { [weak self] in
            let hash = ShellQuote.quote(commit.hash)
            self?.run(commit.isMerge ? "git revert --no-edit -m 1 \(hash)" : "git revert --no-edit \(hash)")
        }
    }

    func show(_ commit: GitCommit) { run("git show \(ShellQuote.quote(commit.hash))") }

    func continueOperation() {
        guard let op = operation else { return }
        run("git -c core.editor=true \(op.command) --continue")
    }

    func abortOperation() {
        guard let op = operation else { return }
        ask("Abort the \(op.title.lowercased())?", "Your branch returns to how it was before.", "Abort", destructive: true) { [weak self] in
            self?.run("git \(op.command) --abort")
        }
    }

    private func run(_ command: String) { session?.runCommand(command) }

    /// Shows an inline confirmation (driver runs act immediately).
    private func ask(_ message: String, _ detail: String, _ title: String, destructive: Bool = false, perform: @escaping () -> Void) {
        #if DEBUG
        if DebugDriver.isRunning { perform(); return }
        #endif
        pending = PendingAction(message: message, detail: detail, title: title, destructive: destructive, perform: perform)
    }

    func confirmPending() {
        let action = pending
        pending = nil
        action?.perform()
    }
}
