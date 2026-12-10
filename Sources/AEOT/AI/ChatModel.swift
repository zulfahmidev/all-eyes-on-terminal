import Foundation
import AEOTCore
import Observation

/// The AI chat of one terminal tab. Kept in memory only. The AI sees only what the user
/// shares: picked blocks, selected text, or (after asking) the tab's recent output.
@MainActor
@Observable
final class ChatModel {
    enum State: Equatable {
        case done, streaming, stopped
        case failed(String)
        /// No connection set up for chat (the view offers Open AI Settings).
        case notConfigured
        /// The question looks like it's about the output: share the tab's blocks?
        case needsPermission
    }

    struct Entry: Identifiable, Equatable {
        let id = UUID()
        var role: AIMessage.Role
        var text: String
        /// What the message is about, e.g. "npm test · exit 1".
        var attachments: [String] = []
        var state: State = .done
    }

    /// What a question carries to the AI.
    struct Context {
        var blocks: [BlockSnapshot] = []
        var selection: BlockTextSelection?
        /// The tab's recent blocks (only after the user allowed it).
        var shareRecent = false

        var isEmpty: Bool { blocks.isEmpty && selection == nil && !shareRecent }
    }

    enum Permission { case once, tab, deny }

    private(set) var entries: [Entry] = []
    private(set) var isBusy = false
    /// "Allow for this tab": questions about the output share the recent blocks without asking.
    private(set) var sharesOutput = false

    @ObservationIgnored weak var session: TerminalSession?
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var lastAsk: (question: String, context: Context)?
    /// A question waiting for the share decision.
    @ObservationIgnored private var pending: (question: String, history: [AIMessage], userEntry: UUID, card: UUID)?

    static let recentLabel = "This tab\u{2019}s output"

    var isWaitingForPermission: Bool { pending != nil }

    func ask(_ question: String, context: Context = Context()) {
        let question = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !isBusy, pending == nil, !question.isEmpty, session != nil else { return }
        let history = entries.compactMap { e -> AIMessage? in
            guard e.state == .done || e.state == .stopped, !e.text.isEmpty else { return nil }
            return AIMessage(role: e.role, text: e.text)
        }
        var context = context
        let user = Entry(role: .user, text: question, attachments: Self.labels(context))
        entries.append(user)
        guard AppAI.ready(.chat) != nil else {
            entries.append(Entry(role: .assistant, text: "", state: .notConfigured))
            return
        }
        // Nothing picked: only questions about the output may share the tab's blocks, and
        // only once the user says so.
        if context.isEmpty, LogIntent.needsOutput(question) {
            if sharesOutput {
                context.shareRecent = true
                setAttachments(Self.labels(context), of: user.id)
            } else {
                let card = Entry(role: .assistant, text: "", state: .needsPermission)
                entries.append(card)
                pending = (question, history, user.id, card.id)
                return
            }
        }
        run(question, context: context, history: history)
    }

    /// The answer to the share card of the pending question.
    func resolvePermission(_ choice: Permission) {
        guard let p = pending else { return }
        pending = nil
        entries.removeAll { $0.id == p.card }
        var context = Context()
        if choice == .tab { sharesOutput = true }
        if choice != .deny {
            context.shareRecent = true
            setAttachments(Self.labels(context), of: p.userEntry)
        }
        run(p.question, context: context, history: p.history)
    }

    /// Stops sharing the tab's output without asking ("Allow for this tab" undone).
    func stopSharingOutput() { sharesOutput = false }

    private func setAttachments(_ labels: [String], of id: UUID) {
        if let i = entries.firstIndex(where: { $0.id == id }) { entries[i].attachments = labels }
    }

    private func run(_ question: String, context: Context, history: [AIMessage]) {
        guard let session, let (connection, model) = AppAI.ready(.chat) else {
            entries.append(Entry(role: .assistant, text: "", state: .notConfigured))
            return
        }
        lastAsk = (question, context)
        let recent = context.shareRecent
            ? session.blocks.filter { $0.command != nil || !$0.lines.isEmpty }.suffix(ChatPrompt.maxBlocks + 1).map(Self.context)
            : []
        let attached = context.blocks.map(Self.context)
        let selection = context.selection.map { SelectionContext(command: $0.command, text: $0.text) }
        let folder = session.currentDirectory, branch = session.branch
        let secrets = Redactor.secretValues(session.environment.variables + (session.inheritedEnvironment?.variables ?? []))
        let budget = connection.contextChars

        let answer = Entry(role: .assistant, text: "", state: .streaming)
        entries.append(answer)
        isBusy = true
        task = Task { [weak self] in
            let request = await Task.detached(priority: .userInitiated) {
                // Redact whole blocks before trimming, so a cut can't split a secret's markers.
                let clean = { (b: BlockContext) -> BlockContext in
                    var b = b
                    b.lines = Redactor.redact(b.lines.joined(separator: "\n"), secrets: secrets).components(separatedBy: "\n")
                    return b
                }
                let cleanSelection = selection.map { SelectionContext(command: $0.command, text: Redactor.redact($0.text, secrets: secrets)) }
                var r = ChatPrompt.build(folder: folder, branch: branch, recent: recent.map(clean), attached: attached.map(clean),
                                         selection: cleanSelection, history: history, question: question, budget: budget)
                r.messages = r.messages.map { AIMessage(role: $0.role, text: Redactor.redact($0.text, secrets: secrets)) }
                return r
            }.value
            if Task.isCancelled {
                self?.finish(answer.id, cancelled: true, failure: nil)
                return
            }
            var failure: String?
            do {
                for try await delta in AppAI.stream(request, connection: connection, model: model) {
                    self?.append(delta, to: answer.id)
                }
            } catch {
                failure = error.localizedDescription
            }
            self?.finish(answer.id, cancelled: Task.isCancelled, failure: failure)
        }
    }

    func stop() {
        if let p = pending {
            // Stopped before deciding: nothing is sent.
            pending = nil
            if let i = entries.firstIndex(where: { $0.id == p.card }) { entries[i].state = .stopped }
        }
        task?.cancel()
    }

    /// Asks the last question again (after a failure).
    func retry() {
        guard !isBusy, pending == nil, let last = lastAsk else { return }
        if entries.last?.role == .assistant { entries.removeLast() }
        if entries.last?.role == .user { entries.removeLast() }
        let history = entries.compactMap { e -> AIMessage? in
            guard e.state == .done || e.state == .stopped, !e.text.isEmpty else { return nil }
            return AIMessage(role: e.role, text: e.text)
        }
        entries.append(Entry(role: .user, text: last.question, attachments: Self.labels(last.context)))
        run(last.question, context: last.context, history: history)
    }

    func clear() {
        stop()
        entries = []
        lastAsk = nil
    }

    #if DEBUG
    /// Scripted rendering checks: a finished exchange without calling an AI.
    func debugAppend(question: String, answer: String) {
        entries.append(Entry(role: .user, text: question))
        entries.append(Entry(role: .assistant, text: answer))
    }
    #endif

    /// Streamed text not shown yet: tokens are shown in batches (every ~50 ms), not one
    /// redraw of the whole answer per token.
    @ObservationIgnored private var pendingText: [UUID: String] = [:]
    @ObservationIgnored private var flushScheduled = false

    private func append(_ delta: String, to id: UUID) {
        pendingText[id, default: ""] += delta
        guard !flushScheduled else { return }
        flushScheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in self?.flushPendingText() }
    }

    private func flushPendingText() {
        flushScheduled = false
        let pending = pendingText
        pendingText = [:]
        for (id, text) in pending {
            if let i = entries.firstIndex(where: { $0.id == id }) { entries[i].text += text }
        }
    }

    private func finish(_ id: UUID, cancelled: Bool, failure: String?) {
        flushPendingText()
        task = nil
        isBusy = false
        guard let i = entries.firstIndex(where: { $0.id == id }) else { return }
        if cancelled {
            entries[i].state = .stopped
        } else if let failure {
            entries[i].state = .failed(failure)
        } else {
            entries[i].state = .done
        }
    }

    // MARK: Blocks as text

    static func context(_ block: BlockSnapshot) -> BlockContext {
        // Wrapped rows joined back into the lines the program printed (a secret split by
        // the wrap is then still found by the redactor).
        var lines = SoftWrap.join(block.lines.map { $0.map(\.text).joined() }, continues: block.continues)
            .components(separatedBy: "\n")
        if block.hiddenLineCount > 0 { lines.insert("\u{2026} (\(block.hiddenLineCount) earlier lines not shown)", at: 0) }
        return BlockContext(command: block.command, exitCode: block.exitCode, duration: block.duration,
                            directory: block.directory, lines: lines)
    }

    static func labels(_ context: Context) -> [String] {
        var labels = context.blocks.map(label)
        if let sel = context.selection { labels.append(selectionLabel(sel)) }
        if context.shareRecent { labels.append(recentLabel) }
        return labels
    }

    static func selectionLabel(_ selection: BlockTextSelection) -> String {
        let n = selection.lineCount
        return "Selected text \u{00B7} \(n) line\(n == 1 ? "" : "s")"
    }

    static func label(_ block: BlockSnapshot) -> String {
        let command = block.command ?? "Startup output"
        if block.isRunning { return "\(command) \u{00B7} running" }
        if let code = block.exitCode { return "\(command) \u{00B7} exit \(code)" }
        return command
    }
}

extension TerminalSession {
    /// "Ask AI" on a block: shows the panel's AI page and asks about that block only.
    func askAI(about block: BlockSnapshot, question: String = "Explain this block.") {
        AppPanel.showTabPanel()
        UserDefaults.standard.set("ai", forKey: "inspectorTab")
        chat.ask(question, context: ChatModel.Context(blocks: [block]))
    }
}
