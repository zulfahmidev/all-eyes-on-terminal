import AppKit
import SwiftUI

/// Embeds a session's long-lived terminal view; the same NSView is reused across updates.
struct TerminalViewHost: NSViewRepresentable {
    let session: TerminalSession
    /// At the prompt nobody sees or types into the terminal: hiding it (it keeps its
    /// size) spares redrawing it for every chunk of output.
    var hidden = false

    func makeNSView(context: Context) -> AEOTTerminalView {
        session.terminalView.isHidden = hidden
        return session.terminalView
    }

    func updateNSView(_ nsView: AEOTTerminalView, context: Context) {
        if nsView.isHidden != hidden { nsView.isHidden = hidden }
    }
}
