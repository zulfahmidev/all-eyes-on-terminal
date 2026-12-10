import AppKit
import AEOTCore
import SwiftUI

/// Inspector → AI: a chat about this tab's blocks.
struct AIChatView: View {
    let session: TerminalSession
    private var chat: ChatModel { session.chat }
    @State private var draft = ""
    @FocusState private var composerFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            if AppAI.ready(.chat) == nil && chat.entries.isEmpty {
                notConfigured.frame(maxHeight: .infinity)
            } else {
                transcript
            }
            Divider()
            composer
        }
    }

    private var header: some View {
        HStack(spacing: 6) {
            Text("AI").font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
            if let (c, model) = AppAI.ready(.chat) {
                Text(model.isEmpty ? c.name : "\(c.name) \u{00B7} \(model)")
                    .font(.system(size: 10)).foregroundStyle(.tertiary).lineLimit(1)
            }
            Spacer()
            if chat.sharesOutput {
                Button { chat.stopSharingOutput() } label: {
                    Label("Sharing output", systemImage: "lock.open").font(.system(size: 10))
                }
                .buttonStyle(.borderless).hoverHighlight()
                .controlSize(.small)
                .help("Questions about the output share this tab\u{2019}s recent blocks. Click to ask first again.")
            }
            Button("Clear") { chat.clear() }
                .buttonStyle(.borderless).hoverHighlight()
                .controlSize(.small)
                .disabled(chat.entries.isEmpty)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    private var notConfigured: some View {
        VStack(spacing: 8) {
            Image(systemName: "sparkles").font(.system(size: 24)).foregroundStyle(.tertiary)
            Text("AI isn\u{2019}t set up").font(.headline)
            Text("Choose a connection for Chat in Settings \u{2192} AI. Claude Code works without an API key.")
                .font(.system(size: 11)).foregroundStyle(.secondary).multilineTextAlignment(.center)
            Button("Open AI Settings", action: openAISettings).padding(.top, 4)
        }
        .padding(20)
    }

    private func openAISettings() {
        AppPanel.openSettings(.ai)
    }

    private var transcript: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if chat.entries.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Ask about this tab\u{2019}s output").font(.system(size: 13, weight: .semibold))
                            Text("Click a block (\u{2318}-click for more) or select text to share only that. Without a selection, questions about the output ask before sharing this tab\u{2019}s blocks; other questions share nothing. The AI can\u{2019}t read files or run commands.")
                                .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    ForEach(chat.entries) { entry in
                        EntryView(entry: entry, onRetry: { chat.retry() }, onOpenSettings: openAISettings,
                                  onPermission: { chat.resolvePermission($0) })
                            .id(entry.id)
                    }
                    Color.clear.frame(height: 1).id("bottom")
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .environment(\.insertCommand, session.mode == .input ? InsertAction(session: session) : nil)
            .onChange(of: chat.entries.last?.text) { proxy.scrollTo("bottom", anchor: .bottom) }
            .onChange(of: chat.entries.count) { proxy.scrollTo("bottom", anchor: .bottom) }
            .onAppear { proxy.scrollTo("bottom", anchor: .bottom) }
        }
    }

    /// The picked blocks, in the order they appear in the tab.
    private var pickedBlocks: [BlockSnapshot] {
        // Not reading the blocks when none is picked keeps streaming output from redrawing this page.
        guard !session.selectedBlockIDs.isEmpty else { return [] }
        let ids = Set(session.selectedBlockIDs)
        return session.blocks.filter { ids.contains($0.id) }
    }

    private var context: ChatModel.Context {
        ChatModel.Context(blocks: pickedBlocks, selection: session.textSelection)
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(pickedBlocks) { block in
                chip(ChatModel.label(block), icon: "rectangle.on.rectangle", help: "Don\u{2019}t include this block") {
                    session.select(block: block.id, extend: true)
                }
            }
            if let selection = session.textSelection {
                chip(ChatModel.selectionLabel(selection), icon: "text.quote", help: "Don\u{2019}t include the selected text") {
                    session.clearTextSelection()
                }
            }
            composerRow
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }

    private func chip(_ label: String, icon: String, help: String, remove: @escaping () -> Void) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon).font(.system(size: 10))
            Text(label).lineLimit(1).truncationMode(.middle)
            Button(action: remove) {
                Image(systemName: "xmark").font(.system(size: 8, weight: .bold))
                    .frame(width: 16, height: 16).contentShape(Rectangle())
            }
            .buttonStyle(.hoverPlain)
            .help(help)
        }
        .font(.system(size: 10, design: .monospaced))
        .padding(.horizontal, 7).padding(.vertical, 3)
        .background(Capsule().fill(Color.accentColor.opacity(0.15)))
    }

    private var composerRow: some View {
        HStack(alignment: .bottom, spacing: 8) {
            TextField("Ask about the output\u{2026}", text: $draft, axis: .vertical)
                .textFieldStyle(.plain)
                .font(.system(size: 12))
                .lineLimit(1...6)
                .focused($composerFocused)
                .onSubmit(send)
            if chat.isBusy || chat.isWaitingForPermission {
                Button { chat.stop() } label: {
                    Image(systemName: "stop.circle.fill").font(.system(size: 16)).frame(width: 26, height: 26).contentShape(Rectangle())
                }
                    .buttonStyle(.hoverPlain)
                    .help("Stop")
            } else {
                Button(action: send) {
                    Image(systemName: "arrow.up.circle.fill").font(.system(size: 16)).frame(width: 26, height: 26).contentShape(Rectangle())
                }
                    .buttonStyle(.hoverPlain)
                    .foregroundStyle(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? Color.secondary : Color.accentColor)
                    .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .help("Send")
            }
        }
    }

    private func send() {
        let text = draft
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !chat.isBusy, !chat.isWaitingForPermission else { return }
        draft = ""
        chat.ask(text, context: context)
    }
}

private struct EntryView: View {
    let entry: ChatModel.Entry
    let onRetry: () -> Void
    let onOpenSettings: () -> Void
    let onPermission: (ChatModel.Permission) -> Void

    var body: some View {
        if entry.role == .user {
            VStack(alignment: .trailing, spacing: 4) {
                ForEach(entry.attachments, id: \.self) { a in
                    Label(a, systemImage: "rectangle.on.rectangle")
                        .font(.system(size: 10, design: .monospaced))
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Capsule().fill(Color.primary.opacity(0.08)))
                }
                Text(entry.text)
                    .font(.system(size: 12))
                    .textSelection(.enabled)
                    .padding(.horizontal, 10).padding(.vertical, 7)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.accentColor.opacity(0.16)))
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        } else {
            VStack(alignment: .leading, spacing: 6) {
                if !entry.text.isEmpty { MarkdownText(text: entry.text) }
                switch entry.state {
                case .streaming where entry.text.isEmpty:
                    ProgressView().controlSize(.small)
                case .stopped:
                    Text("Stopped").font(.system(size: 10)).foregroundStyle(.tertiary)
                case .failed(let message):
                    VStack(alignment: .leading, spacing: 4) {
                        Label(message, systemImage: "exclamationmark.triangle")
                            .font(.system(size: 11)).foregroundStyle(.red)
                            .fixedSize(horizontal: false, vertical: true)
                        HStack {
                            Button("Retry", action: onRetry)
                            Button("Open AI Settings", action: onOpenSettings)
                        }
                        .controlSize(.small)
                    }
                case .needsPermission:
                    permissionCard
                case .notConfigured:
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Set up AI in Settings \u{2192} AI to get answers.").font(.system(size: 11)).foregroundStyle(.secondary)
                        Button("Open AI Settings", action: onOpenSettings).controlSize(.small)
                    }
                default:
                    EmptyView()
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

extension EntryView {
    /// Inline question: share the tab's output for a question that seems to be about it?
    var permissionCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: "lock").font(.system(size: 11)).foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Share this tab\u{2019}s output with the AI?")
                        .font(.system(size: 12, weight: .semibold))
                    Text("The question looks like it\u{2019}s about the output. Sharing sends the last \(ChatPrompt.maxBlocks) blocks; env values are redacted. To share less, select blocks or text and ask again.")
                        .font(.system(size: 11)).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            HStack(spacing: 6) {
                Button("Allow once") { onPermission(.once) }
                Button("Allow for this tab") { onPermission(.tab) }
                Button("Don\u{2019}t share") { onPermission(.deny) }
            }
            .controlSize(.small)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.06)))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.primary.opacity(0.1)))
    }
}

/// Markdown answer: headings, lists, quotes, rules and paragraphs with inline formatting,
/// and boxed monospaced code blocks with Copy.
struct MarkdownText: View {
    let text: String
    @Environment(\.insertCommand) private var insertCommand

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(MarkdownBlocks.parse(text).enumerated()), id: \.offset) { _, block in
                blockView(block)
            }
        }
        .textSelection(.enabled)
        // Links in answers come from untrusted text: only web links may open.
        .environment(\.openURL, OpenURLAction { SafeLinks.canOpen($0) ? .systemAction : .discarded })
    }

    @ViewBuilder
    private func blockView(_ block: MarkdownBlock) -> some View {
        switch block {
        case .heading(let level, let text):
            Text(Self.inline(text))
                .font(.system(size: level <= 1 ? 15 : level == 2 ? 14 : 13, weight: .semibold))
                .padding(.top, 4)
                .fixedSize(horizontal: false, vertical: true)
        case .paragraph(let text):
            Text(Self.inline(text))
                .font(.system(size: 12))
                .fixedSize(horizontal: false, vertical: true)
        case .listItem(let marker, let text, let level):
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(marker)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .frame(minWidth: 12, alignment: .trailing)
                Text(Self.inline(text))
                    .font(.system(size: 12))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.leading, CGFloat(level) * 14)
        case .quote(let text):
            Text(Self.inline(text))
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.leading, 10)
                .overlay(alignment: .leading) { Rectangle().fill(Color.secondary.opacity(0.4)).frame(width: 2) }
        case .code(let code):
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 10) {
                    Spacer()
                    Button("Copy") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(code, forType: .string)
                    }
                    .buttonStyle(.borderless).hoverHighlight()
                    .controlSize(.mini)
                    // Puts the command in the input box; the user reads it and presses Enter.
                    Button("Insert") { insertCommand?.insert(code) }
                        .buttonStyle(.borderless).hoverHighlight()
                        .controlSize(.mini)
                        .disabled(insertCommand == nil)
                        .help(insertCommand == nil ? "Available at the prompt" : "Put in the command box (you press Enter to run)")
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    Text(code)
                        .font(.system(size: 11, design: .monospaced))
                        .fixedSize()
                }
            }
            .padding(8)
            .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.06)))
        case .rule:
            Divider().padding(.vertical, 2)
        }
    }

    private static func inline(_ s: String) -> AttributedString {
        (try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(s)
    }
}

/// "Insert" for code blocks in AI answers. Equatable (by tab), so the answers aren't redrawn
/// just because the chat page was.
struct InsertAction: Equatable {
    let session: TerminalSession

    @MainActor func insert(_ text: String) { session.insertCommand(text) }

    static func == (a: InsertAction, b: InsertAction) -> Bool { a.session === b.session }
}

/// nil: not available, e.g. while a command runs.
private struct InsertCommandKey: EnvironmentKey {
    static let defaultValue: InsertAction? = nil
}

extension EnvironmentValues {
    var insertCommand: InsertAction? {
        get { self[InsertCommandKey.self] }
        set { self[InsertCommandKey.self] = newValue }
    }
}
