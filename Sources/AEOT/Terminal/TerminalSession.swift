import AppKit
import AEOTCore
import Observation
import SwiftTerm

/// One terminal tab: a login shell in a PTY, plus the state the UI needs about it.
@MainActor
@Observable
final class TerminalSession: Identifiable {
    let id = UUID()
    @ObservationIgnored let terminalView: AEOTTerminalView
    @ObservationIgnored let inputTextView: InputTextView
    @ObservationIgnored let inputScrollView: NSScrollView
    private(set) var mode: TerminalMode = .input
    private(set) var currentDirectory: String?
    /// Whether the shell (not another program) currently owns the terminal.
    private(set) var atPrompt = true
    var history = InputHistory()
    /// Source Control panel state for this tab's folder.
    @ObservationIgnored let sourceControl = SourceControlModel()
    /// Graph (branch compare) panel state for this tab's folder.
    @ObservationIgnored let graph = GraphModel()
    /// AI chat about this tab's blocks (memory only).
    @ObservationIgnored let chat = ChatModel()
    /// ⌘F find in this tab's output.
    @ObservationIgnored let search = LogSearchModel()
    /// Blocks picked with a click (⌘-click adds more), oldest pick first. They are
    /// highlighted and are the only blocks the AI chat sends.
    var selectedBlockIDs: [Int] = []
    /// Text selected in a block's output (the AI chat sends only this text).
    private(set) var textSelection: BlockTextSelection? {
        didSet { if (textSelection != nil) != hasTextSelection { hasTextSelection = textSelection != nil } }
    }
    /// Changes only when a selection appears or goes (the block list holds still meanwhile),
    /// not on every drag event like `textSelection`.
    private(set) var hasTextSelection = false
    /// The block text view holding `textSelection` (one selection at a time).
    @ObservationIgnored private(set) weak var selectionView: BlockTextView?
    /// The tab's notes (Notes page). Kept with the tab; saved in its workspace. Never sent to AI.
    var note = ""
    /// Per-block output filters (only matching lines are shown), and the block whose
    /// floating filter box is open.
    var blockFilters: [Int: LineFilter] = [:]
    var openFilterBlockID: Int?
    /// Filter results per block, kept until the block's lines or the filter change (the
    /// list redraws often while output streams).
    @ObservationIgnored private var filterCache: [Int: (version: Int, filter: LineFilter, indices: [Int], error: String?)] = [:]

    /// The lines an active filter shows in `block` (nil: no active filter), its regex error,
    /// and a key that changes with them.
    func filterResult(for block: BlockSnapshot) -> (indices: [Int], error: String?, key: Int)? {
        guard let filter = blockFilters[block.id], filter.isActive else { return nil }
        var h = Hasher()
        h.combine(block.version)
        h.combine(filter)
        if let c = filterCache[block.id], c.filter == filter,
           // A regex that was too slow isn't tried again on every new line, only when changed.
           c.version == block.version || c.error == LogSearch.tooSlowError {
            return (c.indices, c.error, h.finalize())
        }
        let r = filter.apply(to: block.lines.map { $0.map(\.text).joined() })
        if filterCache.count > 50 { filterCache.removeAll() }
        filterCache[block.id] = (block.version, filter, r.indices, r.error)
        return (r.indices, r.error, h.finalize())
    }
    /// Bumped when the block list should jump back to the newest output (a command was sent).
    private(set) var scrollToBottomRequest = 0

    /// A click on a block: picks only that block (or unpicks it); with ⌘, adds or removes it.
    func select(block blockID: Int, extend: Bool) {
        if extend {
            if let i = selectedBlockIDs.firstIndex(of: blockID) { selectedBlockIDs.remove(at: i) } else { selectedBlockIDs.append(blockID) }
        } else {
            selectedBlockIDs = selectedBlockIDs == [blockID] ? [] : [blockID]
        }
    }

    /// A block text view's selection changed (nil or empty: nothing selected there).
    func textSelectionChanged(in view: BlockTextView, blockID: Int, command: String?, text: String?) {
        if let text, !text.isEmpty {
            let old = selectionView
            selectionView = view
            textSelection = BlockTextSelection(blockID: blockID, command: command, text: text)
            // Selecting in another block clears the previous selection.
            if let old, old !== view { old.setSelectedRange(NSRange(location: old.selectedRange().location, length: 0)) }
        } else if selectionView === view || selectionView == nil {
            selectionView = nil
            textSelection = nil
        }
    }

    func clearTextSelection() {
        let view = selectionView
        selectionView = nil
        textSelection = nil
        view?.setSelectedRange(NSRange(location: view?.selectedRange().location ?? 0, length: 0))
    }

    func clearSelections() {
        selectedBlockIDs = []
        clearTextSelection()
    }
    /// Blocks shown in input mode, oldest first (restored blocks, then this shell's).
    private(set) var blocks: [BlockSnapshot] = []
    /// Where this tab's output is saved (`tablogs/<logID>/`).
    private(set) var logID: UUID
    @ObservationIgnored private let logWriter: TabLogWriter
    /// Saved file key of each block (restored blocks keep theirs).
    @ObservationIgnored private var blockKeys: [Int: String] = [:]
    /// Blocks brought back from the saved output, shown before this shell's blocks.
    private var restored: [BlockSnapshot] = []
    /// When the restored output was saved (nil: nothing restored).
    private(set) var restoredAt: Date?
    /// The newest restored block (the "Restored" divider goes after it).
    var lastRestoredBlockID: Int? { restored.last?.id }
    @ObservationIgnored private var logTimer: Timer?
    /// Saved output is loading; a `clear` meanwhile means it isn't wanted any more.
    @ObservationIgnored private var restorePending = false
    @ObservationIgnored private var clearedDuringRestore = false
    /// Bumped on every block change; the list scrolls to the bottom when it changes.
    private(set) var blocksVersion = 0
    private(set) var branch: String?
    /// Context for the folder / branch / node chips (loaded off the main thread).
    private(set) var subfolders: [String] = []
    /// More subfolders exist than are listed.
    private(set) var subfoldersTruncated = false
    /// The folder `subfolders` was read from (it may lag behind `currentDirectory` briefly).
    private(set) var subfoldersParent: String?
    /// nvm's root as seen by this tab's shell (from the active node's path).
    private(set) var nvmRoot: String?
    private(set) var branches: [String] = []
    /// Active node in this tab: "vX.Y.Z" (nvm), "system", or nil when there is no node.
    private(set) var nodeVersion: String?
    private(set) var installedNodeVersions: [String] = []
    /// The folder belongs to a Node.js project (package.json / .nvmrc / .node-version).
    private(set) var isNodeProject = false
    @ObservationIgnored private var contextReadInFlight = false
    @ObservationIgnored private var contextNeedsRefresh = false
    /// After a chip command is sent, "at prompt" stays false until the shell reports the
    /// command (or this deadline passes), so a second quick pick can't run.
    @ObservationIgnored private var pendingCommandDeadline: TimeInterval = 0
    /// When the current command started (shell integration), for the long-running rule.
    @ObservationIgnored private var commandStartedAt: TimeInterval?
    /// User-chosen tab name; nil/empty means "named after the folder".
    var customName: String?
    /// The tab's environment; changes are written for the shell to pick up before the next command.
    var environment = TabEnvironment() {
        didSet { if environment != oldValue { applyEnvironment() } }
    }
    @ObservationIgnored private var appliedEnvNames: Set<String> = []
    /// The tab's aliases (same model as the environment: inherit + overrides).
    var aliases = TabEnvironment() {
        didSet { if aliases != oldValue { applyEnvironment() } }
    }
    @ObservationIgnored private var appliedAliasNames: Set<String> = []
    @ObservationIgnored private var usesEnvFile = false
    @ObservationIgnored private var terminated = false
    /// Set while the Graph page is on screen (its refresh runs several git commands).
    @ObservationIgnored var graphVisible = false
    @ObservationIgnored var onExit: (() -> Void)?

    @ObservationIgnored private var parser = ShellEventParser(nonce: ShellIntegration.makeNonce())
    @ObservationIgnored private var store = BlockStore()
    /// Block emulators; used only on `renderQueue`, so output is parsed and styled off
    /// the main thread.
    @ObservationIgnored private let renderer = BlockRenderer(scrollback: TerminalSession.maxRenderedLines)
    @ObservationIgnored private var renderOrder = RenderOrder()
    @ObservationIgnored private let renderQueue = DispatchQueue(label: "aeot.blocks", qos: .userInitiated)
    @ObservationIgnored private var dirtyBlocks: Set<Int> = []
    @ObservationIgnored private var flushScheduled = false
    @ObservationIgnored private var renderVersion = 0
    /// Set once the shell reports its directory itself (OSC 7); then process polling stops.
    @ObservationIgnored private var shellReportsDirectory = false
    @ObservationIgnored private var lastBranchCheck: TimeInterval = 0
    @ObservationIgnored private var branchReadInFlight = false
    /// Only the selected tab renders its blocks; hidden tabs catch up when shown.
    @ObservationIgnored var isVisible = false {
        didSet {
            guard isVisible && !oldValue else { return }
            scheduleFlush()
            // Hidden tabs skip the periodic branch check and git status: catch up now.
            updateBranch()
            refreshSourceControlIfShown()
        }
    }
    @ObservationIgnored private var flushInterval: TimeInterval = 1.0 / 30.0
    /// Rendering cost is bounded by showing at most this many lines per block.
    nonisolated static let maxRenderedLines = 1000
    /// How often the git branch is re-read, so checkouts made elsewhere show up.
    private static let branchRefreshInterval: TimeInterval = 2

    @ObservationIgnored private let startDirectory: String
    @ObservationIgnored private var shellPath = ShellResolver.fallbackShell
    @ObservationIgnored private var debouncer = ModeDebouncer()
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var lastDirectoryCheck: TimeInterval = 0
    @ObservationIgnored private var delegateProxy: DelegateProxy?
    @ObservationIgnored private var started = false

    #if DEBUG
    deinit { print("[driver] session deinit") }
    #endif

    init(startDirectory: String = NSHomeDirectory(), logID: UUID = UUID()) {
        self.startDirectory = startDirectory
        self.logID = logID
        logWriter = TabLogWriter(logID: logID)
        self.currentDirectory = startDirectory
        terminalView = AEOTTerminalView(frame: NSRect(x: 0, y: 0, width: 800, height: 500))
        terminalView.installClipboardGuard()
        terminalView.font = NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)
        terminalView.optionAsMetaKey = true

        inputTextView = InputTextView()
        inputScrollView = NSScrollView()
        inputScrollView.drawsBackground = false
        inputScrollView.borderType = .noBorder
        inputScrollView.hasVerticalScroller = true
        inputScrollView.autohidesScrollers = true
        inputScrollView.documentView = inputTextView
        inputTextView.session = self
        terminalView.owner = self
        sourceControl.session = self
        graph.session = self
        chat.session = self
        Self.installKeyForwarding()
        Self.installClickRefocus()
    }

    var title: String {
        if let name = customName?.trimmingCharacters(in: .whitespaces), !name.isEmpty { return name }
        return folderTitle
    }

    var folderTitle: String {
        TabTitle.title(forDirectory: currentDirectory, home: NSHomeDirectory(),
                       fallback: (shellPath as NSString).lastPathComponent)
    }

    var hasCustomName: Bool { !(customName?.trimmingCharacters(in: .whitespaces).isEmpty ?? true) }

    /// The global environment this tab inherits, if it still exists.
    var inheritedEnvironment: EnvironmentSet? { AppEnvironments.store.environment(environment.inheritsFrom) }
    /// The global alias set this tab inherits, if it still exists.
    var inheritedAliases: EnvironmentSet? { AppAliases.store.environment(aliases.inheritsFrom) }

    func tabVariables(_ kind: VarKind) -> TabEnvironment { kind == .environment ? environment : aliases }
    func setTabVariables(_ kind: VarKind, _ value: TabEnvironment) {
        if kind == .environment { environment = value } else { aliases = value }
    }
    func inherited(_ kind: VarKind) -> EnvironmentSet? { kind == .environment ? inheritedEnvironment : inheritedAliases }

    var displayPath: String {
        TabTitle.displayPath(currentDirectory, home: NSHomeDirectory())
    }

    var hasRunningProcess: Bool { !atPrompt }

    /// For the General page.
    var shellName: String { (shellPath as NSString).lastPathComponent }
    var shellPID: pid_t? { terminalView.process.map { $0.shellPid > 0 ? $0.shellPid : nil } ?? nil }
    /// When the running command started (wall clock), nil when idle.
    private(set) var runningSince: Date?
    /// The running command's line, nil when idle.
    private(set) var runningCommand: String?

    /// Whether any command was ever run in this tab. Sticky: `clear` doesn't reset it, and
    /// it also covers shells without AEOT's integration (via submitted input).
    var hasRunCommands: Bool { submittedInput || store.hasStartedCommand }
    @ObservationIgnored private var submittedInput = false

    /// Called by the input box for every non-blank submission.
    func noteSubmitted() {
        submittedInput = true
        scrollToBottomRequest += 1
    }

    func start() {
        guard !started else { return }
        started = true
        let env = ProcessInfo.processInfo.environment
        shellPath = ShellResolver.resolve(environment: env, isExecutable: FileManager.default.isExecutableFile(atPath:))

        let proxy = DelegateProxy(session: self)
        delegateProxy = proxy
        terminalView.processDelegate = proxy
        terminalView.onData = { [weak self] bytes in self?.ingest(bytes) }

        var childEnv = Self.childEnvironment(from: env)
        // Markers must carry this tab's nonce; without integration none are accepted.
        let nonce = ShellIntegration.makeNonce()
        parser = ShellEventParser(nonce: nonce)
        if let dir = Self.integrationDirectory, (try? ShellIntegration.installZsh(in: dir)) != nil {
            let extra = ShellIntegration.environment(for: shellPath, integrationDirectory: dir,
                                                     userZdotdir: env["ZDOTDIR"], nonce: nonce)
            childEnv.merge(extra) { _, new in new }
            usesEnvFile = !extra.isEmpty
        }
        if usesEnvFile {
            // zsh loads the tab's env file after the user's startup files, and again
            // before every command when it changed.
            childEnv["AEOT_ENV_FILE"] = AppEnvironments.sessionFile(for: id).path
            applyEnvironment()
        } else {
            // Other shells: the tab's env applies only when the shell starts.
            childEnv.merge(environment.effective(global: inheritedEnvironment)) { _, new in new }
        }
        observeGlobalEnvironments()
        updateBranch()

        terminalView.startProcess(executable: shellPath, args: [], environment: childEnv.map { "\($0.key)=\($0.value)" },
                                  execName: ShellResolver.loginArgv0(for: shellPath),
                                  currentDirectory: startDirectory)

        let timer = Timer(timeInterval: 0.05, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        // Lets macOS coalesce the wakeups of all tabs' timers (energy use).
        timer.tolerance = 0.025
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer

        // Saves output of a running command now and then (hidden tabs render for it).
        let logTimer = Timer(timeInterval: 5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.saveLogTick() }
        }
        logTimer.tolerance = 1
        RunLoop.main.add(logTimer, forMode: .common)
        self.logTimer = logTimer
    }

    func send(_ bytes: [UInt8]) {
        terminalView.send(data: ArraySlice(bytes))
    }

    /// Terminal colours for the current theme. The default background is clear so the
    /// window's (possibly translucent) background shows through.
    func apply(palette: TerminalPalette) {
        terminalView.installColors(palette.ansi)
        terminalView.nativeForegroundColor = palette.foreground
        terminalView.nativeBackgroundColor = palette.background.withAlphaComponent(0)
        terminalView.caretColor = .controlAccentColor
        terminalView.selectedTextBackgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.35)
        terminalView.needsDisplay = true
    }

    /// Gives keyboard focus to the input box in input mode, otherwise to the terminal.
    func focusActiveView(retries: Int = 3) {
        let target: NSView = mode == .input ? inputTextView : terminalView
        guard let window = target.window else {
            if retries > 0 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
                    self?.focusActiveView(retries: retries - 1)
                }
            }
            return
        }
        if window.firstResponder !== target { window.makeFirstResponder(target) }
    }

    func terminate() {
        terminated = true
        chat.stop()
        sourceControl.stopGenerating()
        timer?.invalidate()
        timer = nil
        logTimer?.invalidate()
        logTimer = nil
        if usesEnvFile { try? FileManager.default.removeItem(at: AppEnvironments.sessionFile(for: id)) }
        inputTextView.onTextChange = nil
        terminalView.terminate()
    }

    private func refresh() {
        guard let process = terminalView.process, process.running else { return }
        let snapshot = PTYInspector.snapshot(fd: process.childfd, shellPid: process.shellPid,
                                             alternateScreen: terminalView.isAlternateScreen)
        let now = ProcessInfo.processInfo.systemUptime
        // With shell integration the markers say exactly when a command runs (this also
        // covers builtins like `read`, which run inside the shell process itself).
        var promptNow = shellReportsDirectory ? !store.isCommandRunning : snapshot.shellAtPrompt
        if now < pendingCommandDeadline { promptNow = false }
        if atPrompt != promptNow { atPrompt = promptNow }
        if !store.isCommandRunning {
            commandStartedAt = nil
            if runningSince != nil { runningSince = nil }
            if runningCommand != nil { runningCommand = nil }
        }
        let runningFor = commandStartedAt.map { now - $0 }
        let newMode = debouncer.update(ModeDetector.mode(for: snapshot, commandRunningFor: runningFor), now: now)
        if newMode != mode { mode = newMode }

        if isVisible, now - lastBranchCheck >= Self.branchRefreshInterval {
            // Picks up checkouts made from another app or terminal (hidden tabs catch up
            // when shown, and at every prompt).
            updateBranch()
        }

        if !shellReportsDirectory, now - lastDirectoryCheck >= 0.5 {
            lastDirectoryCheck = now
            if let dir = PTYInspector.currentDirectory(of: process.shellPid), dir != currentDirectory {
                currentDirectory = dir
                updateBranch()
            }
        }
    }

    fileprivate func processDidExit() {
        timer?.invalidate()
        timer = nil
        onExit?()
    }

    @ObservationIgnored private static var keyMonitor: Any?
    @ObservationIgnored private static var clickMonitor: Any?

    /// After a click in an AEOT window, the caret goes back to the input box unless the
    /// click went to something that takes typing (a text field) or selected block text
    /// (to copy it), or a command has the keyboard. Runs once the click (and any drag) is
    /// over: `.default` run-loop mode skips the text views' selection tracking.
    private static func installClickRefocus() {
        guard clickMonitor == nil else { return }
        clickMonitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { event in
            let window = event.window
            RunLoop.main.perform(inModes: [.default]) {
                MainActor.assumeIsolated { refocusInput(in: window) }
            }
            return event
        }
    }

    private static func refocusInput(in window: NSWindow?) {
        guard let window, window.isKeyWindow,
              let session = TabStore.allStores.first(where: { $0.window === window })?.selectedSession,
              session.mode == .input, !session.search.isVisible else { return }
        let responder = window.firstResponder
        if responder === session.inputTextView { return }
        if let text = responder as? NSTextView {
            // Selected block text stays selected for copying; other text views are fields.
            guard let block = text as? BlockTextView, block.selectedRange().length == 0 else { return }
        }
        window.makeFirstResponder(session.inputTextView)
    }

    /// In input mode the input box is the only place that takes typing: a key pressed
    /// while focus is elsewhere in the window (a block, the sidebar, the terminal) moves
    /// focus to the input box and is delivered there.
    private static func installKeyForwarding() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if copySelectedBlockText(event) { return nil }
            guard !event.modifierFlags.contains(.command),
                  let window = event.window, let store = TabStore.allStores.first(where: { $0.window === window }),
                  let session = store.selectedSession, session.mode != .direct,
                  let responder = event.window?.firstResponder,
                  // Only views that don't take text themselves; text fields (e.g. in the
                  // environment panel) keep their keys.
                  responder is AEOTTerminalView || responder is BlockTextView || responder is NSTableView
                    || responder is InputTextView || responder === event.window
            else { return event }
            // At the prompt keys belong to the input box; while a command runs, to the program.
            let target: NSView = session.mode == .input ? session.inputTextView : session.terminalView
            if responder !== target { event.window?.makeFirstResponder(target) }
            return event
        }
    }

    /// ⌘C copies the text selected in a block even when the keyboard focus moved elsewhere
    /// (e.g. to the input box or the running program) since it was selected.
    private static func copySelectedBlockText(_ event: NSEvent) -> Bool {
        guard event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
              event.charactersIgnoringModifiers == "c",
              let window = event.window,
              let session = TabStore.allStores.first(where: { $0.window === window })?.selectedSession,
              session.mode != .direct,
              let view = session.selectionView, view.window === window, view.selectedRange().length > 0 else { return false }
        // A text field or text view with its own selection copies that instead.
        if let text = window.firstResponder as? NSTextView, text !== view, text.selectedRange().length > 0 { return false }
        view.copy(nil)
        return true
    }

    private static func childEnvironment(from env: [String: String]) -> [String: String] {
        var vars = env
        vars["TERM"] = "xterm-256color"
        vars["TERM_PROGRAM"] = "AEOT"
        vars["COLORTERM"] = "truecolor"
        if vars["LANG"] == nil { vars["LANG"] = "en_US.UTF-8" }
        return vars
    }

    private static var integrationDirectory: URL? {
        // Inside the data folder in use (a test run's scratch folder too), never created before
        // AppMigration has moved the old one over.
        AppEnvironments.supportDirectory.appendingPathComponent("shell-integration/zsh")
    }

    // MARK: - Environment

    /// Writes the env script the shell sources before its next command.
    private func applyEnvironment() {
        guard usesEnvFile, !terminated else { return }
        let effective = environment.effective(global: inheritedEnvironment)
        let aliasMap = aliases.effective(global: inheritedAliases)
        let script = EnvScript.script(effective: effective, previouslyApplied: appliedEnvNames)
            + AliasScript.script(aliases: aliasMap, previouslyApplied: appliedAliasNames)
        appliedEnvNames.formUnion(effective.keys)
        appliedAliasNames.formUnion(aliasMap.keys)
        let url = AppEnvironments.sessionFile(for: id)
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? PrivateFile.write(Data(script.utf8), to: url)
    }

    /// Re-applies when the inherited global environment changes.
    private func observeGlobalEnvironments() {
        withObservationTracking {
            _ = AppEnvironments.store.environments
            _ = AppAliases.store.environments
        } onChange: { [weak self] in
            DispatchQueue.main.async {
                guard let self, self.started, !self.terminated else { return }
                self.applyEnvironment()
                self.observeGlobalEnvironments()
            }
        }
    }

    // MARK: - Blocks

    /// `clear` / Ctrl+L: empties the block list (a running block stays).
    func clearBlocks() {
        store.clear()
        if restorePending { clearedDuringRestore = true }
        if !restored.isEmpty || restoredAt != nil {
            restored = []
            restoredAt = nil
        }
        let live = Set(store.blocks.map(\.id))
        let renderer = renderer
        renderQueue.async { renderer.retain(live: live, finished: []) }
        publishBlocks()
    }

    /// Splits PTY output into screen bytes and shell events; feeds the (hidden) main
    /// terminal and the block model.
    private func ingest(_ bytes: ArraySlice<UInt8>) {
        let now = ProcessInfo.processInfo.systemUptime
        var blockOutput: [(Int, [UInt8])] = []
        var sawMarker = false
        for event in parser.feed(bytes) {
            switch event {
            case .output(let out):
                terminalView.feed(byteArray: ArraySlice(out))
            case .commandStart(let command):
                // The full-screen terminal only ever shows the current command's output.
                terminalView.clearLocally()
                pendingCommandDeadline = 0
                commandStartedAt = now
                runningSince = Date()
                runningCommand = command
            case .currentDirectory(let dir):
                shellReportsDirectory = true
                if dir != currentDirectory {
                    currentDirectory = dir
                    updateBranch()
                    RecentDirectories.add(dir)
                }
            case .commandEnd(let exitCode):
                if let started = commandStartedAt {
                    CommandNotifier.shared.commandFinished(in: self, command: runningCommand, exitCode: exitCode,
                                                           duration: now - started)
                }
            case .promptStart:
                // A command may have switched branches (git checkout, git switch …).
                updateBranch()
                refreshChipContext()
                sourceControl.isStale = true
                // A command may have created or removed folders.
                folderListCache.removeAll()
                refreshSourceControlIfShown()
                if graphVisible { graph.refresh() }
            case .toolPath(let tool, let path):
                if tool == "node" {
                    let version = NodeVersions.version(fromNodePath: path)
                    if version != nodeVersion { nodeVersion = version }
                    if let root = NodeVersions.nvmRoot(fromNodePath: path), root != nvmRoot {
                        nvmRoot = root
                        refreshChipContext()
                    }
                }
            default:
                break
            }
            if case .output = event {} else { sawMarker = true }
            let changed = store.apply(event, now: now)
            for id in changed {
                if case .output(let out) = event { blockOutput.append((id, out)) }
                dirtyBlocks.insert(id)
            }
            if case .commandEnd = event, let last = store.blocks.last,
               last.command?.trimmingCharacters(in: .whitespacesAndNewlines) == "clear" {
                flushBlockOutput(&blockOutput)
                clearBlocks()
            }
        }
        flushBlockOutput(&blockOutput)
        // Plain output doesn't change the mode by itself; the timer polls for that.
        if sawMarker { refresh() }
        if !dirtyBlocks.isEmpty { scheduleFlush() }
    }

    /// Hands block output to the background emulators (in order, one dispatch per chunk).
    private func flushBlockOutput(_ pending: inout [(Int, [UInt8])]) {
        guard !pending.isEmpty else { return }
        let work = pending
        pending = []
        let cols = terminalView.columns
        let renderer = renderer
        renderQueue.async {
            for (id, bytes) in work { renderer.feed(id, bytes, cols: cols) }
        }
    }

    /// Re-wraps block output after the terminal width changed.
    fileprivate func terminalResized(cols: Int) {
        // Only the running block follows the new width; finished blocks keep their wrapping.
        let ids = store.blocks.filter(\.isRunning).map(\.id)
        dirtyBlocks.formUnion(ids)
        let renderer = renderer
        renderQueue.async { renderer.resize(ids, cols: cols) }
        scheduleFlush()
    }

    /// git status runs at each prompt only when its result is on screen (this tab's
    /// General or Source Control page); otherwise it waits until it is shown.
    func refreshSourceControlIfShown() {
        guard isVisible, sourceControl.isStale else { return }
        let defaults = UserDefaults.standard
        let inspectorShown = AppPanel.mode == .tab
        let page = defaults.string(forKey: "inspectorTab") ?? InspectorTab.general.rawValue
        guard inspectorShown, page == InspectorTab.general.rawValue || page == InspectorTab.sourceControl.rawValue else { return }
        sourceControl.refresh()
    }

    private func scheduleFlush() {
        guard isVisible, !flushScheduled else { return }
        flushScheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + flushInterval) { [weak self] in
            guard let self else { return }
            guard isVisible else { flushScheduled = false; return }
            publishBlocks { [weak self] cost in
                guard let self else { return }
                // Back off while rendering is expensive so typing and PTY reads stay responsive.
                flushInterval = min(max(1.0 / 30.0, cost * 3), 0.5)
                flushScheduled = false
                if !dirtyBlocks.isEmpty { scheduleFlush() }
            }
        }
    }

    /// Styles changed blocks on the render queue, then publishes them on the main thread.
    /// `completion` gets the time it took.
    private func publishBlocks(completion: ((TimeInterval) -> Void)? = nil) {
        let started = ProcessInfo.processInfo.systemUptime
        let (toRender, live, finished) = takeRenderWork()
        let seq = renderOrder.next()
        let renderer = renderer
        renderQueue.async { [weak self] in
            let rendered = renderer.render(toRender, limit: Self.maxRenderedLines)
            renderer.retain(live: live, finished: finished)
            DispatchQueue.main.async {
                guard let self else { return }
                self.apply(rendered, rendering: toRender, seq: seq)
                // Measured on the next turn, so the SwiftUI and text-view updates this publish
                // caused count too (they are most of the cost while a log streams).
                DispatchQueue.main.async { completion?(ProcessInfo.processInfo.systemUptime - started) }
            }
        }
    }

    /// Blocks to style now (changed or never published), the live ids, and the finished
    /// blocks whose emulators can go after this render.
    private func takeRenderWork() -> (toRender: Set<Int>, live: Set<Int>, finished: Set<Int>) {
        let dirty = dirtyBlocks
        dirtyBlocks = []
        let published = Set(blocks.map(\.id))
        let ids = store.blocks.map(\.id)
        let toRender = Set(ids.filter { dirty.contains($0) || !published.contains($0) })
        // Finished blocks before the newest one get no more output: after this render
        // their emulators can go (their lines stay in the snapshot).
        let finished = Set(store.blocks.dropLast().filter { !$0.isRunning }.map(\.id))
        return (toRender, Set(ids), finished)
    }

    /// Renders and publishes pending output right away (before saving at quit).
    private func publishBlocksNow() {
        let (toRender, live, finished) = takeRenderWork()
        let seq = renderOrder.next()
        let renderer = renderer
        let rendered = renderQueue.sync {
            let r = renderer.render(toRender, limit: Self.maxRenderedLines)
            renderer.retain(live: live, finished: finished)
            return r
        }
        apply(rendered, rendering: toRender, seq: seq)
    }

    // MARK: - Saved output

    /// Every 5 s: hidden tabs don't render as output arrives, so render here; then let the
    /// writer save a running block that is due.
    private func saveLogTick() {
        if !isVisible, !dirtyBlocks.isEmpty { publishBlocks() }
        logWriter.tick()
    }

    /// Saves everything now (quit, workspace switch, window close); a running block is
    /// saved as stopped for `reason`.
    func flushLog(stopped reason: StopReason?) {
        publishBlocksNow()
        logWriter.flush(blocks, keys: blockKeys, stopped: reason)
    }

    /// The tab is closed for good: its saved output goes.
    func deleteLog() {
        logWriter.deleteAll()
    }

    /// Save As from another workspace: the blocks so far stay with the old log; a new,
    /// empty log saves only what runs from now on.
    func startNewLog() {
        logID = UUID()
        logWriter.startNew(logID, leaving: Array(blockKeys.values))
    }

    /// Loads this tab's saved output (off the main thread) and shows it before new blocks.
    func restoreLog() {
        restorePending = true
        clearedDuringRestore = false
        logWriter.beginRestore()
        let (store, id) = (AppTabLogs.store, logID)
        AppTabLogs.queue.async { [weak self] in
            let loaded = store.load(logID: id)
            DispatchQueue.main.async { self?.showRestored(loaded.blocks, savedAt: loaded.savedAt) }
        }
    }

    private func showRestored(_ saved: [SavedBlock], savedAt: Date?) {
        guard !terminated else { return }
        restorePending = false
        guard !saved.isEmpty, !clearedDuringRestore else {
            // Nothing to show: saving resumes with this session's blocks.
            logWriter.finishRestore([], keys: blockKeys, discardSaved: clearedDuringRestore)
            logWriter.tick()
            return
        }
        var snaps: [BlockSnapshot] = []
        for (i, b) in saved.enumerated() {
            renderVersion += 1
            let id = i - saved.count  // -count … -1, oldest first
            blockKeys[id] = b.key
            snaps.append(BlockSnapshot(id: id, command: b.command, directory: b.directory, duration: b.duration,
                                       isRunning: false, isFailed: b.isFailed, exitCode: b.exitCode, lines: b.lines,
                                       continues: b.continues, hiddenLineCount: b.hiddenLineCount, version: renderVersion, stopped: b.stopped))
        }
        restored = snaps
        restoredAt = savedAt
        logWriter.finishRestore(snaps, keys: blockKeys, discardSaved: false)
        // Publishing the merged list hands the writer every block (restored + new).
        apply([:], rendering: [])
    }

    /// `seq` (from `renderOrder`): lines from an older render than a block's last applied
    /// one are ignored (an async render can land after `publishBlocksNow`).
    private func apply(_ rendered: [Int: BlockRenderer.Rendered], rendering: Set<Int>, seq: Int? = nil) {
        let previous = Dictionary(uniqueKeysWithValues: blocks.map { ($0.id, $0) })
        var next: [BlockSnapshot] = []
        next.reserveCapacity(store.blocks.count)
        for block in store.blocks {
            var snap = previous[block.id] ?? BlockSnapshot(id: block.id, command: block.command, directory: block.directory,
                                                            duration: nil, isRunning: true, isFailed: false, lines: [],
                                                            hiddenLineCount: 0, version: 0)
            snap.command = block.command
            snap.directory = block.directory
            snap.duration = block.duration
            snap.isRunning = block.isRunning
            snap.isFailed = block.isFailed
            snap.isAwaitingInput = block.isAwaitingInput
            snap.exitCode = block.exitCode
            if let r = rendered[block.id], seq.map({ renderOrder.accept(block: block.id, from: $0) }) ?? true {
                var lines = r.lines
                var continues = r.continues
                // A line that never ran begins with the line editor's newline: drop it.
                if block.neverRan {
                    while lines.first?.isEmpty == true {
                        lines.removeFirst()
                        if !continues.isEmpty { continues.removeFirst() }
                    }
                }
                let hidden = r.total - r.lines.count
                if lines != snap.lines || hidden != snap.hiddenLineCount || continues != snap.continues {
                    snap.lines = lines
                    snap.continues = continues
                    snap.hiddenLineCount = hidden
                    renderVersion += 1
                    snap.version = renderVersion
                }
            } else if rendering.contains(block.id), previous[block.id] == nil {
                // No output (yet), e.g. `cd`.
                snap.lines = []
            }
            next.append(snap)
            if blockKeys[block.id] == nil { blockKeys[block.id] = UUID().uuidString }
        }
        // Restored blocks count toward the block cap; the oldest go first.
        let overflow = restored.count + next.count - BlockStore.maxBlocks
        if overflow > 0, !restored.isEmpty { restored.removeFirst(min(overflow, restored.count)) }
        next = restored + next
        if blockKeys.count > next.count {
            let ids = Set(next.map(\.id))
            blockKeys = blockKeys.filter { ids.contains($0.key) }
        }
        if renderOrder.count > store.blocks.count { renderOrder.keep(Set(store.blocks.map(\.id))) }
        if next != blocks {
            blocks = next
            blocksVersion += 1
            let live = Set(next.map(\.id))
            if selectedBlockIDs.contains(where: { !live.contains($0) }) { selectedBlockIDs.removeAll { !live.contains($0) } }
            if let id = textSelection?.blockID, !live.contains(id) { clearTextSelection() }
            if blockFilters.keys.contains(where: { !live.contains($0) }) { blockFilters = blockFilters.filter { live.contains($0.key) } }
            if let id = openFilterBlockID, !live.contains(id) { openFilterBlockID = nil }
            logWriter.update(next, keys: blockKeys)
        }
    }

    /// Reads the git branch off the main thread: file access can block (e.g. while macOS
    /// asks for permission to a protected folder) and must never freeze the UI.
    // MARK: - Chips

    /// nvm's directory if nvm looks installed: `$NVM_DIR` or `~/.nvm` holding `nvm.sh`
    /// (classic install) or `versions/node` (Homebrew install keeps nvm.sh elsewhere).
    static let nvmDirectory: URL? = {
        let env = ProcessInfo.processInfo.environment["NVM_DIR"].map { URL(fileURLWithPath: $0) }
        let candidate = env ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(".nvm")
        let fm = FileManager.default
        let looksInstalled = fm.fileExists(atPath: candidate.appendingPathComponent("nvm.sh").path)
            || fm.fileExists(atPath: candidate.appendingPathComponent("versions/node").path)
        return looksInstalled ? candidate : nil
    }()

    /// Whether this tab can switch node versions with nvm.
    var hasNvm: Bool { nvmRoot != nil || Self.nvmDirectory != nil }

    // MARK: - Autocomplete

    @ObservationIgnored private var folderListCache: [String: [PathEntry]] = [:]
    @ObservationIgnored private var folderListLoading: Set<String> = []

    /// The inline suggestion (full text) for what's typed in the input box, if any.
    func suggestion(for text: String) -> String? {
        guard atPrompt, let dir = currentDirectory else { return nil }
        return Autocomplete.suggestion(for: text, directory: dir, home: NSHomeDirectory(),
                                       history: AppHistory.history, list: { [weak self] in self?.entries(in: $0) })
    }

    /// Files and folders inside `dir`, read in the background (a folder can be slow or
    /// behind a privacy prompt) and cached until the next prompt; the suggestion updates
    /// when ready.
    private func entries(in dir: String) -> [PathEntry]? {
        if let cached = folderListCache[dir] { return cached }
        guard !folderListLoading.contains(dir) else { return nil }
        folderListLoading.insert(dir)
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let entries = Self.pathEntries(dir)
            DispatchQueue.main.async {
                guard let self else { return }
                self.folderListLoading.remove(dir)
                if self.folderListCache.count > 50 { self.folderListCache.removeAll() }
                self.folderListCache[dir] = entries
                self.inputTextView.updateSuggestion(force: true)
            }
        }
        return nil
    }

    /// Up to 5000 names in `dir` (hidden ones too; completion shows them only for a "."),
    /// folders and symlinks to folders marked, sorted; [] if unreadable.
    nonisolated private static func pathEntries(_ dir: String) -> [PathEntry] {
        let url = URL(fileURLWithPath: dir)
        let items = (try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
                                                                  options: [])) ?? []
        return items.prefix(5000).map { item in
            let values = try? item.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            let isDirectory = values?.isSymbolicLink == true
                ? (try? item.resolvingSymlinksInPath().resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
                : values?.isDirectory == true
            return PathEntry(name: item.lastPathComponent, isDirectory: isDirectory)
        }
        .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// Runs a command for the user, as if typed into the input box (only at the prompt).
    func runCommand(_ text: String) {
        guard atPrompt, mode == .input,
              // Defense in depth: values are quoted, so a raw control byte means a bug.
              !text.unicodeScalars.contains(where: { $0.value < 0x20 || $0.value == 0x7f }) else { return }
        history.record(text)
        AppHistory.record(text, directory: currentDirectory)
        noteSubmitted()
        send(SubmitEncoder.encode(text, atPrompt: true))
        // Until the shell reports the command, don't accept a second pick.
        atPrompt = false
        pendingCommandDeadline = ProcessInfo.processInfo.systemUptime + 1.5
    }

    /// "Insert" on a command in an AI answer: puts it in the input box (cleaned of control
    /// characters) for the user to review and run with Enter. Never runs it.
    func insertCommand(_ text: String) {
        let clean = InsertText.clean(text)
        // At the prompt only: just after a command starts, text could reach that command.
        guard mode == .input, atPrompt, !clean.isEmpty else { return }
        inputTextView.setCommand(clean)
        inputTextView.window?.makeFirstResponder(inputTextView)
    }

    /// ▶ on an alias: runs it, or, when it places its arguments ($1, $@…), puts
    /// "name " in the input box for the user to type them.
    func runAlias(_ name: String, command: String) {
        guard AliasName.isValid(name), mode == .input else { return }
        if AliasArgs.usesArguments(command) {
            inputTextView.setCommand(name + " ")
            inputTextView.window?.makeFirstResponder(inputTextView)
        } else {
            runCommand(name)
        }
    }

    /// Reloads subfolders, local branches and installed node versions in the background.
    private func refreshChipContext() {
        guard let dir = currentDirectory else { return }
        // A request while a read is running is remembered and served right after it.
        guard !contextReadInFlight else { contextNeedsRefresh = true; return }
        contextReadInFlight = true
        contextNeedsRefresh = false
        let inRepo = branch != nil
        let nvm = nvmRoot.map { URL(fileURLWithPath: $0) } ?? Self.nvmDirectory
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let (folders, truncated) = Self.listSubfolders(dir)
            let branchList = inRepo ? Self.listBranches(dir) : []
            let versions = nvm.map(NodeVersions.installed(in:)) ?? []
            let nodeProject = NodeProject.isNodeProject(dir, home: NSHomeDirectory(), fileExists: FileManager.default.fileExists(atPath:))
            DispatchQueue.main.async {
                guard let self else { return }
                self.contextReadInFlight = false
                if self.subfolders != folders { self.subfolders = folders }
                if self.subfoldersParent != dir { self.subfoldersParent = dir }
                if self.subfoldersTruncated != truncated { self.subfoldersTruncated = truncated }
                if self.branches != branchList { self.branches = branchList }
                if self.installedNodeVersions != versions { self.installedNodeVersions = versions }
                if self.isNodeProject != nodeProject { self.isNodeProject = nodeProject }
                if self.contextNeedsRefresh || self.currentDirectory != dir { self.refreshChipContext() }
            }
        }
    }

    nonisolated static let subfolderLimit = 500

    /// Visible folders (including symlinks to folders) in `dir`, and whether the list was cut.
    nonisolated private static func listSubfolders(_ dir: String) -> ([String], Bool) {
        let folders = subfolderNames(dir)
        return (Array(folders.prefix(subfolderLimit)), folders.count > subfolderLimit)
    }

    /// All visible folders (including symlinks to folders) in `dir`, sorted; [] if unreadable.
    nonisolated private static func subfolderNames(_ dir: String) -> [String] {
        let url = URL(fileURLWithPath: dir)
        let items = (try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
                                                                  options: [.skipsHiddenFiles])) ?? []
        return items.filter { item in
            let values = try? item.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            if values?.isSymbolicLink == true {
                return (try? item.resolvingSymlinksInPath().resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
            }
            return values?.isDirectory == true
        }
        .map(\.lastPathComponent)
        .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    nonisolated private static func listBranches(_ dir: String) -> [String] {
        Array(GitBranch.localBranches(at: dir).prefix(50))
    }

    private func updateBranch() {
        lastBranchCheck = ProcessInfo.processInfo.systemUptime
        guard let dir = currentDirectory else { branch = nil; return }
        // One read at a time: a read can block (macOS privacy prompt) and must not pile up.
        guard !branchReadInFlight else { return }
        branchReadInFlight = true
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let found = GitBranch.current(at: dir)
            DispatchQueue.main.async {
                guard let self else { return }
                self.branchReadInFlight = false
                if self.currentDirectory == dir {
                    if self.branch != found {
                        self.branch = found
                        self.refreshChipContext()
                    }
                } else {
                    self.updateBranch()
                }
            }
        }
    }
}

/// Receives SwiftTerm's process callbacks (delivered on the main queue).
private final class DelegateProxy: LocalProcessTerminalViewDelegate {
    weak var session: TerminalSession?

    init(session: TerminalSession) { self.session = session }

    func sizeChanged(source: LocalProcessTerminalView, newCols: Int, newRows: Int) {
        MainActor.assumeIsolated { session?.terminalResized(cols: newCols) }
    }
    func setTerminalTitle(source: LocalProcessTerminalView, title: String) {}
    func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}

    func processTerminated(source: TerminalView, exitCode: Int32?) {
        MainActor.assumeIsolated { session?.processDidExit() }
    }
}
