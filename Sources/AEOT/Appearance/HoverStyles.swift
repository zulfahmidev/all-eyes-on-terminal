import AppKit
import SwiftUI

/// Pointing-hand cursor while the pointer is over the view (shows it can be clicked).
/// macOS 15+: SwiftUI's own pointer style (SwiftUI manages the cursor itself and overrides
/// AppKit cursor rects). macOS 14: an AppKit cursor rect.
struct PointerOnHover: ViewModifier {
    @Environment(\.isEnabled) private var isEnabled

    func body(content: Content) -> some View {
        if #available(macOS 15.0, *) {
            content.pointerStyle(isEnabled ? .link : nil)
        } else {
            content.background(PointerCursorArea(enabled: isEnabled))
        }
    }
}

private struct PointerCursorArea: NSViewRepresentable {
    var enabled: Bool

    final class AreaView: NSView {
        var enabled = true {
            didSet { if enabled != oldValue { window?.invalidateCursorRects(for: self) } }
        }

        override func resetCursorRects() {
            if enabled { addCursorRect(bounds, cursor: .pointingHand) }
        }

        // Never takes clicks: the SwiftUI content above handles them.
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }

    func makeNSView(context: Context) -> AreaView {
        let view = AreaView()
        view.enabled = enabled
        return view
    }

    func updateNSView(_ nsView: AreaView, context: Context) {
        nsView.enabled = enabled
    }
}

/// Pointer cursor plus a faint rounded highlight behind the view on hover.
struct HoverHighlight: ViewModifier {
    var highlight = true
    var cornerRadius: CGFloat = 5
    @State private var hovering = false
    @Environment(\.isEnabled) private var isEnabled

    func body(content: Content) -> some View {
        content
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(Color.primary.opacity(highlight && hovering && isEnabled ? 0.09 : 0))
            )
            .onHover { hovering = $0 }
            .modifier(PointerOnHover())
    }
}

extension View {
    func pointerOnHover() -> some View { modifier(PointerOnHover()) }
    func hoverHighlight(_ enabled: Bool = true, cornerRadius: CGFloat = 5) -> some View {
        modifier(HoverHighlight(highlight: enabled, cornerRadius: cornerRadius))
    }
}

/// Like `.plain`, plus the hover highlight and pointer cursor (dimmed while pressed or disabled).
struct HoverPlainButtonStyle: ButtonStyle {
    var highlight = true

    func makeBody(configuration: Configuration) -> some View {
        PlainLabel(configuration: configuration, highlight: highlight)
    }

    private struct PlainLabel: View {
        let configuration: Configuration
        let highlight: Bool
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            configuration.label
                .opacity(!isEnabled ? 0.4 : configuration.isPressed ? 0.6 : 1)
                .hoverHighlight(highlight)
        }
    }
}

extension ButtonStyle where Self == HoverPlainButtonStyle {
    static var hoverPlain: HoverPlainButtonStyle { HoverPlainButtonStyle() }
    /// Pointer cursor only (for buttons that draw their own hover state).
    static var hoverPlainNoHighlight: HoverPlainButtonStyle { HoverPlainButtonStyle(highlight: false) }
}

/// The system's default button, a touch brighter on hover, with the pointer cursor. Set at
/// the root of a window; buttons with an explicit style keep their own.
struct HoverDefaultButtonStyle: PrimitiveButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        DefaultButton(configuration: configuration)
    }

    private struct DefaultButton: View {
        let configuration: Configuration
        @State private var hovering = false
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            Button(configuration)
                .buttonStyle(.automatic)
                .brightness(hovering && isEnabled ? 0.08 : 0)
                .onHover { hovering = $0 }
                .pointerOnHover()
        }
    }
}
