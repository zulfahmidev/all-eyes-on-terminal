import AppKit
import SwiftUI

/// Hosts a session's long-lived input scroll view and reports the height its text needs.
struct InputBox: NSViewRepresentable {
    let session: TerminalSession
    @Binding var height: CGFloat

    static let lineHeight: CGFloat = {
        let f = InputTextView.inputFont
        return ceil(NSLayoutManager().defaultLineHeight(for: f))
    }()
    static let maxLines: CGFloat = 8

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = session.inputScrollView
        // Capture only the scroll view (weakly) and the binding — never `self`/the session,
        // which would keep a closed tab alive through its own text view.
        let height = $height
        session.inputTextView.onTextChange = { [weak scroll] in
            guard let scroll else { return }
            DispatchQueue.main.async { Self.recomputeHeight(of: scroll, height: height) }
        }
        DispatchQueue.main.async { Self.recomputeHeight(of: scroll, height: height) }
        return scroll
    }

    func updateNSView(_ nsView: NSScrollView, context: Context) {}

    private static func recomputeHeight(of scroll: NSScrollView, height: Binding<CGFloat>) {
        guard let tv = scroll.documentView as? NSTextView,
              let layout = tv.layoutManager, let container = tv.textContainer else { return }
        layout.ensureLayout(for: container)
        let used = layout.usedRect(for: container).height
        let clamped = min(max(used, Self.lineHeight), Self.lineHeight * Self.maxLines)
        if abs(clamped - height.wrappedValue) > 0.5 { height.wrappedValue = clamped }
    }
}
