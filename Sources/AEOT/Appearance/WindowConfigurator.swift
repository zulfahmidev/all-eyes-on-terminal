import AEOTCore
import AppKit
import SwiftUI

/// Makes the hosting window transparent-capable with a blended title bar, and hands it back.
struct WindowConfigurator: NSViewRepresentable {
    let onWindow: (NSWindow) -> Void

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async { [weak view] in
            guard let window = view?.window else { return }
            window.titlebarAppearsTransparent = true
            // AEOT draws its own thin top bar (with the tab title) in the title bar area.
            window.titleVisibility = .hidden
            window.styleMask.insert(.fullSizeContentView)
            window.isOpaque = false
            window.backgroundColor = .clear
            // AEOT draws smaller window buttons in its top bar (full screen keeps the system ones).
            let fullScreen = window.styleMask.contains(.fullScreen)
            for kind in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
                window.standardWindowButton(kind)?.isHidden = !fullScreen
            }
            onWindow(window)
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {}
}

/// Blurs what is behind the window. `.dark` is a deep, dim blur (like Warp's); `.light`
/// is macOS's standard window material.
struct BehindWindowBlur: NSViewRepresentable {
    var style: BlurStyle = .light

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.blendingMode = .behindWindow
        view.state = .active
        apply(to: view)
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) { apply(to: nsView) }

    private func apply(to view: NSVisualEffectView) {
        switch style {
        case .light:
            view.material = .underWindowBackground
            view.appearance = nil
        case .dark:
            view.material = .hudWindow
            view.appearance = NSAppearance(named: .darkAqua)
        }
    }
}
