import AppKit
import SwiftTerm

/// SwiftTerm's local-process view. PTY output is routed through `onData` (which
/// strips shell-integration markers) before it reaches the screen.
final class AEOTTerminalView: LocalProcessTerminalView {
    /// Receives every chunk of PTY output on the main queue. When set, the handler is
    /// responsible for feeding the screen (via `feed(byteArray:)`).
    var onData: ((ArraySlice<UInt8>) -> Void)?
    weak var owner: TerminalSession?

    var isAlternateScreen: Bool {
        terminal?.isCurrentBufferAlternate ?? false
    }

    var columns: Int { terminal?.cols ?? 80 }

    override func dataReceived(slice: ArraySlice<UInt8>) {
        if let onData { onData(slice) } else { super.dataReceived(slice: slice) }
    }

    /// Links in program output (OSC 8 or detected) can say anything: only web links open;
    /// files and folders are revealed in Finder, never launched; other schemes are ignored.
    override func requestOpenLink(source: TerminalView, link: String, params: [String: String]) {
        if let url = URL(string: link), let scheme = url.scheme?.lowercased() {
            switch scheme {
            case "http", "https": NSWorkspace.shared.open(url)
            case "file" where url.isFileURL: NSWorkspace.shared.activateFileViewerSelecting([url])
            default: break
            }
            return
        }
        let path = (link as NSString).expandingTildeInPath
        if FileManager.default.fileExists(atPath: path) {
            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
        }
    }

    /// Program output must never read the clipboard (OSC 52 queries). SwiftTerm answers them
    /// from its delegate, which `LocalProcessTerminalView` is itself and can't be overridden:
    /// a guard takes its place, forwards everything else, and refuses clipboard reads, so a
    /// query the output filter misses is still never answered.
    private lazy var clipboardGuard = ClipboardGuard(view: self)

    func installClipboardGuard() {
        terminalDelegate = clipboardGuard
    }

    /// Wipes this view's screen and scrollback locally, without touching the PTY.
    func clearLocally() {
        feed(text: "\u{1b}[H\u{1b}[2J\u{1b}[3J")
    }
}

/// Forwards SwiftTerm's view callbacks to the terminal view, except clipboard reads.
final class ClipboardGuard: TerminalViewDelegate {
    private weak var view: AEOTTerminalView?

    init(view: AEOTTerminalView) { self.view = view }

    private var base: TerminalViewDelegate? { view }

    func clipboardRead(source: TerminalView) -> Data? { nil }

    func sizeChanged(source: TerminalView, newCols: Int, newRows: Int) { base?.sizeChanged(source: source, newCols: newCols, newRows: newRows) }
    func setTerminalTitle(source: TerminalView, title: String) { base?.setTerminalTitle(source: source, title: title) }
    func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) { base?.hostCurrentDirectoryUpdate(source: source, directory: directory) }
    func send(source: TerminalView, data: ArraySlice<UInt8>) { base?.send(source: source, data: data) }
    func scrolled(source: TerminalView, position: Double) { base?.scrolled(source: source, position: position) }
    func requestOpenLink(source: TerminalView, link: String, params: [String: String]) { base?.requestOpenLink(source: source, link: link, params: params) }
    func bell(source: TerminalView) { base?.bell(source: source) }
    func clipboardCopy(source: TerminalView, content: Data) { base?.clipboardCopy(source: source, content: content) }
    func iTermContent(source: TerminalView, content: ArraySlice<UInt8>) { base?.iTermContent(source: source, content: content) }
    func rangeChanged(source: TerminalView, startY: Int, endY: Int) { base?.rangeChanged(source: source, startY: startY, endY: endY) }
}
