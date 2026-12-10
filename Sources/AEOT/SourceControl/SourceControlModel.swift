import AppKit
import AEOTCore
import Observation

/// Runs git in the background (never prompts) for the Source Control panel.
enum GitRunner {
    struct Result { var status: Int32; var output: String; var error: String }

    /// A usable git binary, or nil (no developer tools: don't trigger the install dialog).
    static let gitPath: String? = {
        let env = ProcessInfo.processInfo.environment
        let path = [env["PATH"] ?? "", "/opt/homebrew/bin:/usr/local/bin:/usr/bin"].joined(separator: ":")
        let fm = FileManager.default
        let developerDir = [env["DEVELOPER_DIR"], "/Library/Developer/CommandLineTools", "/Applications/Xcode.app/Contents/Developer"]
            .compactMap { $0 }.first { fm.fileExists(atPath: "\($0)/usr/bin/git") }
        return GitLocator.find(path: path, developerDir: developerDir, fileExists: fm.isExecutableFile(atPath:))
    }()

    /// - Parameter readOnly: AEOT looking at the repo by itself (status, diff, log): config
    ///   that would run programs (filter drivers, signature checks) is switched off. False for
    ///   actions the user asked for (stage, commit…), where e.g. git-lfs filters must run.
    static func run(_ args: [String], in dir: String, readOnly: Bool = true, timeout: TimeInterval = 20) -> Result {
        guard let git = gitPath else { return Result(status: -1, output: "", error: "Git is not installed.") }
        var extraEnv: [String: String] = [:]
        if readOnly {
            let names = rawRun(git, ["config", "-z", "--name-only", "--get-regexp", "^filter\\."], in: dir, env: [:], timeout: 5).output
            extraEnv = GitSafety.environment(for: GitSafety.readOnlyConfig(filterDrivers: GitSafety.filterDrivers(fromConfigNames: names)))
        }
        return rawRun(git, args, in: dir, env: extraEnv, timeout: timeout)
    }

    private static func rawRun(_ git: String, _ args: [String], in dir: String, env extra: [String: String], timeout: TimeInterval) -> Result {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: git)
        // core.fsmonitor names a program in the repo's own config: a folder from an archive
        // could run anything just by being looked at, so AEOT's own git calls never use it.
        p.arguments = ["-C", dir, "-c", "core.quotepath=off", "-c", "color.ui=false", "-c", "core.fsmonitor=false"] + args
        var env = ProcessInfo.processInfo.environment
        env["GIT_TERMINAL_PROMPT"] = "0"
        env["GIT_OPTIONAL_LOCKS"] = "0"
        env["LC_ALL"] = "en_US.UTF-8"
        for key in env.keys where key.hasPrefix("GIT_CONFIG_") { env[key] = nil }
        env.merge(extra) { _, new in new }
        p.environment = env
        let out = Pipe(), err = Pipe()
        p.standardOutput = out
        p.standardError = err
        p.standardInput = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return Result(status: -1, output: "", error: "Couldn\u{2019}t run git.") }
        let deadline = DispatchTime.now() + timeout
        DispatchQueue.global().asyncAfter(deadline: deadline) { if p.isRunning { p.terminate() } }
        let o = out.fileHandleForReading.readDataToEndOfFile()
        let e = err.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return Result(status: p.terminationStatus, output: String(decoding: o, as: UTF8.self),
                      error: String(decoding: e, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines))
    }
}

/// Source Control state for one tab: git status of its folder plus actions.
@MainActor
@Observable
final class SourceControlModel {
    private(set) var status: GitStatus?
    /// nil = not checked yet; false = folder is not in a git repository.
    private(set) var isRepository: Bool?
    private(set) var lastError: String?
    private(set) var isBusy = false
    var commitMessage = ""
    var amend = false
    /// AI is writing the commit message.
    private(set) var isGenerating = false
    private(set) var generateError: String?
    @ObservationIgnored private var generateTask: Task<Void, Never>?

    @ObservationIgnored weak var session: TerminalSession?
    @ObservationIgnored private var refreshInFlight = false
    @ObservationIgnored private var refreshAgain = false
    /// The folder may have changed since the last `git status` (set at each prompt).
    @ObservationIgnored var isStale = true

    var gitAvailable: Bool { GitRunner.gitPath != nil }

    /// Re-reads `git status` in the background.
    func refresh() {
        guard gitAvailable, let dir = session?.currentDirectory else { return }
        isStale = false
        guard !refreshInFlight else { refreshAgain = true; return }
        refreshInFlight = true
        refreshAgain = false
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let r = GitRunner.run(["status", "--porcelain=v2", "--branch", "-z"], in: dir)
            DispatchQueue.main.async {
                guard let self else { return }
                self.refreshInFlight = false
                if r.status == 0 {
                    let parsed = GitStatusParser.parse(r.output)
                    if self.status != parsed { self.status = parsed }
                    if self.isRepository != true { self.isRepository = true }
                } else {
                    self.status = nil
                    self.isRepository = false
                }
                if self.refreshAgain || self.session?.currentDirectory != dir { self.refresh() }
            }
        }
    }

    // MARK: Actions (background)

    func stage(_ paths: [String]) { perform(["add", "--"] + paths) }
    func stageAll() { perform(["add", "-A"]) }
    func unstage(_ paths: [String]) { perform(["reset", "-q", "--"] + paths) }
    func unstageAll() { perform(["reset", "-q"]) }

    /// Files waiting for the inline "Discard?" confirmation.
    var pendingDiscard: [GitFileChange]?

    /// Asks (inline) before discarding working-tree changes or deleting untracked files.
    func discard(_ changes: [GitFileChange]) {
        guard !changes.isEmpty else { return }
        #if DEBUG
        if DebugDriver.isRunning { performDiscard(changes); return }
        #endif
        pendingDiscard = changes
    }

    func confirmDiscard() {
        if let changes = pendingDiscard { performDiscard(changes) }
        pendingDiscard = nil
    }

    private func performDiscard(_ changes: [GitFileChange]) {
        let untracked = changes.filter { $0.code == "?" }.map(\.path)
        let tracked = changes.filter { $0.code != "?" }.map(\.path)
        perform(tracked.isEmpty ? nil : ["checkout", "--"] + tracked,
                then: untracked.isEmpty ? nil : ["clean", "-f", "-q", "--"] + untracked)
    }

    func commit() {
        let message = commitMessage.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !message.isEmpty || amend else { return }
        var args = ["commit", "-q"]
        if amend { args.append("--amend") }
        if message.isEmpty { args.append("--no-edit") } else { args += ["-m", message] }
        perform(args) { [weak self] ok in
            if ok { self?.commitMessage = ""; self?.amend = false }
        }
    }

    // MARK: AI commit message

    /// Writes a commit message from the staged diff (or all changes when nothing is
    /// staged) with the AI set up for commit messages. Returns false when AI isn't set up.
    @discardableResult
    func generateCommitMessage() -> Bool {
        guard let (connection, model) = AppAI.ready(.commitMessage) else { return false }
        guard !isGenerating, let session, let dir = session.currentDirectory else { return true }
        isGenerating = true
        generateError = nil
        let secrets = Redactor.secretValues(session.environment.variables + (session.inheritedEnvironment?.variables ?? []))
        // The connection's Context size, like the chat (capped at the commit prompt's own limit).
        let budget = min(connection.contextChars, CommitPrompt.maxDiffChars)
        generateTask = Task { [weak self] in
            let request: AIRequest? = await Task.detached(priority: .userInitiated) {
                // --no-ext-diff / --no-textconv: never run programs named in the repo's config.
                var diff = GitRunner.run(["diff", "--cached", "--no-color", "--no-ext-diff", "--no-textconv"], in: dir).output
                var untracked: [String] = []
                if diff.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    diff = GitRunner.run(["diff", "--no-color", "--no-ext-diff", "--no-textconv"], in: dir).output
                    untracked = GitRunner.run(["ls-files", "--others", "--exclude-standard"], in: dir).output
                        .split(separator: "\n").prefix(50).map(String.init)
                }
                guard !diff.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !untracked.isEmpty else { return nil }
                let subjects = GitRunner.run(["log", "-10", "--format=%s"], in: dir).output.split(separator: "\n").map(String.init)
                // Redact the whole diff before it is trimmed to the budget.
                diff = Redactor.redact(diff, secrets: secrets)
                var r = CommitPrompt.build(diff: diff, untracked: untracked, recentSubjects: subjects, budget: budget)
                r.messages = r.messages.map { AIMessage(role: $0.role, text: Redactor.redact($0.text, secrets: secrets)) }
                return r
            }.value
            guard let request else {
                self?.finishGenerating(error: "There are no changes to describe.")
                return
            }
            if Task.isCancelled {
                self?.finishGenerating(error: nil)
                return
            }
            var text = ""
            do {
                for try await delta in AppAI.stream(request, connection: connection, model: model) {
                    text += delta
                    self?.commitMessage = text
                }
                self?.commitMessage = CommitPrompt.clean(text)
                self?.finishGenerating(error: nil)
            } catch {
                self?.finishGenerating(error: Task.isCancelled ? nil : error.localizedDescription)
            }
        }
        return true
    }

    func stopGenerating() {
        generateTask?.cancel()
    }

    private func finishGenerating(error: String?) {
        isGenerating = false
        generateTask = nil
        generateError = error
    }

    // MARK: Actions (visible in the tab)

    func fetch() { session?.runCommand("git fetch") }
    func pull() { session?.runCommand("git pull") }
    func push() {
        if status?.upstream == nil, let branch = status?.branch, GitBranches.isSafeName(branch) {
            session?.runCommand("git push -u origin \(ShellQuote.quote(branch))")
        } else {
            session?.runCommand("git push")
        }
    }

    /// Shows a file's diff in the tab (staged diff for staged files).
    func showDiff(_ change: GitFileChange, staged: Bool) {
        let path = ShellQuote.quote(change.path)
        session?.runCommand(staged ? "git diff --cached -- \(path)" : "git diff -- \(path)")
    }

    // MARK: Private

    private func perform(_ args: [String]?, then second: [String]? = nil, completion: ((Bool) -> Void)? = nil) {
        guard let dir = session?.currentDirectory, !isBusy else { return }
        isBusy = true
        lastError = nil
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var results: [GitRunner.Result] = []
            // The user's own actions: the repo's filters (e.g. git-lfs) apply as in a shell.
            if let args { results.append(GitRunner.run(args, in: dir, readOnly: false)) }
            if let second, results.allSatisfy({ $0.status == 0 }) { results.append(GitRunner.run(second, in: dir, readOnly: false)) }
            DispatchQueue.main.async {
                guard let self else { return }
                self.isBusy = false
                let failed = results.first { $0.status != 0 }
                self.lastError = failed.map { $0.error.isEmpty ? $0.output : $0.error }
                completion?(failed == nil)
                self.refresh()
            }
        }
    }
}
