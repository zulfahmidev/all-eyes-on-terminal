import AppKit
import SwiftUI

// AEOT's own dropdowns: a floating panel without an arrow, under (or above) the button
// that opened it. Used for every picker and menu button in the app.

/// One row of a dropdown menu.
struct DropdownEntry: Identifiable {
    let id = UUID()
    var isSeparator = false
    var title = ""
    var icon: String?
    var isChecked = false
    var isEnabled = true
    var isDestructive = false
    var action: () -> Void = {}

    static func item(_ title: String, icon: String? = nil, checked: Bool = false, enabled: Bool = true,
                     destructive: Bool = false, action: @escaping () -> Void) -> DropdownEntry {
        DropdownEntry(title: title, icon: icon, isChecked: checked, isEnabled: enabled, isDestructive: destructive, action: action)
    }

    static var separator: DropdownEntry { DropdownEntry(isSeparator: true) }
}

/// The borderless panel a dropdown lives in (it takes keys, e.g. for a search field).
final class DropdownPanel: NSPanel {
    var onCancel: (() -> Void)?
    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { onCancel?() }
}

/// Shows one dropdown at a time and closes it on a click elsewhere, Esc, or focus loss.
@MainActor
final class DropdownController {
    static let shared = DropdownController()

    private var panel: DropdownPanel?
    private var monitor: Any?
    private var resignObserver: NSObjectProtocol?
    private var onClose: (() -> Void)?
    private var anchorRect: NSRect = .zero
    private var above = false
    private weak var anchor: NSView?
    /// The click that closed a dropdown must not reopen it when it lands on its own button.
    private weak var lastClosedAnchor: NSView?
    private var lastClosedAt: TimeInterval = 0

    var isOpen: Bool { panel != nil }

    #if DEBUG
    var debugDescription: String {
        guard let panel else { return "closed" }
        return "panel=\(panel.frame.size) fitting=\(panel.contentView?.fittingSize ?? .zero)"
    }
    #endif

    func toggle(from anchor: NSView?, content: AnyView, onClose: @escaping () -> Void) -> Bool {
        guard let anchor, let window = anchor.window else { return false }
        if lastClosedAnchor === anchor, ProcessInfo.processInfo.systemUptime - lastClosedAt < 0.3 { return false }
        close()
        self.anchor = anchor
        self.onClose = onClose
        anchorRect = window.convertToScreen(anchor.convert(anchor.bounds, to: nil))

        let panel = DropdownPanel(contentRect: .zero, styleMask: [.borderless], backing: .buffered, defer: true)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .popUpMenu
        panel.isReleasedWhenClosed = false
        panel.appearance = window.effectiveAppearance
        panel.onCancel = { [weak self] in self?.close() }

        let host = DropdownHostingView(rootView: AnyView(content.fixedSize()))
        host.sizingOptions = [.intrinsicContentSize]
        panel.contentView = host
        self.panel = panel
        place(host.fittingSize)
        window.addChildWindow(panel, ordered: .above)
        panel.makeKeyAndOrderFront(nil)
        // SwiftUI lays out lists and scroll views a moment later: size again then.
        DispatchQueue.main.async { [weak host] in if let host { DropdownController.shared.resize(host.fittingSize) } }

        monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] event in
            if let self, event.window !== self.panel {
                self.closeFromClick()
            }
            return event
        }
        resignObserver = NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification, object: panel,
                                                                queue: .main) { _ in
            MainActor.assumeIsolated {
                // A dialog opened from the menu (or another app) took the keys.
                DropdownController.shared.close()
            }
        }
        return true
    }

    func close() {
        guard let panel else { return }
        if let monitor { NSEvent.removeMonitor(monitor) }
        if let resignObserver { NotificationCenter.default.removeObserver(resignObserver) }
        monitor = nil
        resignObserver = nil
        self.panel = nil
        panel.parent?.removeChildWindow(panel)
        panel.orderOut(nil)
        let callback = onClose
        onClose = nil
        callback?()
    }

    private func closeFromClick() {
        lastClosedAnchor = anchor
        lastClosedAt = ProcessInfo.processInfo.systemUptime
        close()
    }

    private func place(_ size: CGSize) {
        guard let panel else { return }
        let screen = (NSScreen.screens.first { $0.frame.intersects(anchorRect) } ?? NSScreen.main)?.visibleFrame ?? .zero
        var x = anchorRect.minX
        x = min(max(x, screen.minX + 4), screen.maxX - size.width - 4)
        var y = anchorRect.minY - 4 - size.height
        above = y < screen.minY + 4
        if above { y = anchorRect.maxY + 4 }
        panel.setFrame(NSRect(x: x, y: y, width: size.width, height: size.height), display: true)
    }

    func resize(_ size: CGSize) {
        guard let panel, size.width > 0, size.height > 0 else { return }
        var frame = panel.frame
        // Below the button the top edge stays put; above it, the bottom edge does.
        if !above { frame.origin.y = frame.maxY - size.height }
        frame.size = size
        panel.setFrame(frame, display: true)
    }
}

/// Resizes the panel whenever its SwiftUI content changes size (search filtering etc.).
private final class DropdownHostingView: NSHostingView<AnyView> {
    override func invalidateIntrinsicContentSize() {
        super.invalidateIntrinsicContentSize()
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            DropdownController.shared.resize(self.fittingSize)
        }
    }
}

/// The panel's look: translucent material, rounded corners, a hairline border.
struct DropdownChrome<Content: View>: View {
    @ViewBuilder var content: () -> Content

    var body: some View {
        content()
            .background(DropdownMaterial())
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.5))
    }
}

private struct DropdownMaterial: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = .menu
        v.blendingMode = .behindWindow
        v.state = .active
        return v
    }
    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}

/// Holds the NSView a dropdown is anchored to.
final class DropdownAnchor {
    weak var view: NSView?
}

private struct DropdownAnchorReader: NSViewRepresentable {
    let anchor: DropdownAnchor
    func makeNSView(context: Context) -> NSView {
        let v = NSView()
        anchor.view = v
        return v
    }
    func updateNSView(_ nsView: NSView, context: Context) { anchor.view = nsView }
}

extension View {
    /// Marks this view as where a dropdown opens from.
    func dropdownAnchor(_ anchor: DropdownAnchor) -> some View {
        background(DropdownAnchorReader(anchor: anchor))
    }
}

/// A button that opens a dropdown. `menu` gets a `dismiss` closure.
struct DropdownButton<Label: View, Menu: View>: View {
    var help: String? = nil
    var onOpenChange: ((Bool) -> Void)? = nil
    @ViewBuilder let label: () -> Label
    @ViewBuilder let menu: (_ dismiss: @escaping () -> Void) -> Menu
    @State private var anchor = DropdownAnchor()

    var body: some View {
        Button(action: open) { label() }
            .buttonStyle(.hoverPlain)
            .dropdownAnchor(anchor)
            .help(help ?? "")
            #if DEBUG
            .onReceive(NotificationCenter.default.publisher(for: Notification.Name("aeot.debug.openDropdown"))) { note in
                if let help, (note.object as? String) == help { open() }
            }
            #endif
    }

    private func open() {
        let content = AnyView(DropdownChrome { menu { DropdownController.shared.close() } })
        if DropdownController.shared.toggle(from: anchor.view, content: content, onClose: { onOpenChange?(false) }) {
            onOpenChange?(true)
        }
    }
}

/// A plain list of menu rows (no search). ↑↓ move, Enter picks, Esc closes.
struct DropdownMenuList: View {
    let entries: [DropdownEntry]
    var minWidth: CGFloat = 180
    /// Long titles are cut in the middle beyond this width (nil: as wide as the longest).
    var maxWidth: CGFloat? = nil
    let dismiss: () -> Void
    @State private var highlighted: UUID?
    @FocusState private var focused: Bool

    private var selectable: [DropdownEntry] { entries.filter { !$0.isSeparator && $0.isEnabled } }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(entries) { entry in
                if entry.isSeparator {
                    Rectangle().fill(Color.primary.opacity(0.1)).frame(height: 1).padding(.vertical, 4).padding(.horizontal, 6)
                } else {
                    DropdownRow(title: entry.title, icon: entry.icon, isChecked: entry.isChecked, isEnabled: entry.isEnabled,
                                isDestructive: entry.isDestructive, isHighlighted: highlighted == entry.id,
                                onHover: { if $0 { highlighted = entry.id } }) { choose(entry) }
                }
            }
        }
        .padding(5)
        .frame(minWidth: minWidth, maxWidth: maxWidth.map { max($0, minWidth) }, alignment: .leading)
        .focusable()
        .focusEffectDisabled()
        .focused($focused)
        .onAppear { focused = true }
        .onKeyPress(.downArrow) { move(1); return .handled }
        .onKeyPress(.upArrow) { move(-1); return .handled }
        .onKeyPress(.return) {
            if let id = highlighted, let entry = selectable.first(where: { $0.id == id }) { choose(entry) }
            return .handled
        }
    }

    private func move(_ step: Int) {
        let items = selectable
        guard !items.isEmpty else { return }
        let i = items.firstIndex { $0.id == highlighted } ?? (step > 0 ? -1 : items.count)
        highlighted = items[(i + step + items.count) % items.count].id
    }

    private func choose(_ entry: DropdownEntry) {
        guard entry.isEnabled else { return }
        dismiss()
        // After the panel is gone (an action may open its own popover or dialog).
        DispatchQueue.main.async { entry.action() }
    }
}

/// One row of a dropdown: optional icon, title, ✓ on the right when checked.
struct DropdownRow: View {
    let title: String
    var icon: String? = nil
    var isChecked = false
    var isEnabled = true
    var isDestructive = false
    var monospaced = false
    var isHighlighted = false
    var onHover: (Bool) -> Void = { _ in }
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let icon {
                    Image(systemName: icon).font(.system(size: 11)).foregroundStyle(.secondary).frame(width: 16)
                }
                Text(title)
                    .font(.system(size: 12, design: monospaced ? .monospaced : .default))
                    .foregroundStyle(isDestructive ? Color.red : .primary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 12)
                if isChecked {
                    Image(systemName: "checkmark").font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 8)
            .frame(height: 26)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(isHighlighted && isEnabled ? Color.primary.opacity(0.1) : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.hoverPlainNoHighlight)
        .disabled(!isEnabled)
        .onHover(perform: onHover)
    }
}

/// A compact picker button (current value + ⌃⌄) that opens a dropdown of options.
struct DropdownPicker<Value: Hashable>: View {
    @Binding var selection: Value
    let options: [(value: Value, title: String)]
    /// Draw a separator after these option indexes (e.g. after "None").
    var separatorsAfter: Set<Int> = []
    var minWidth: CGFloat = 0
    var placeholder = "Choose\u{2026}"

    var body: some View {
        DropdownButton {
            HStack(spacing: 6) {
                Text(options.first { $0.value == selection }?.title ?? placeholder)
                    .font(.system(size: 12))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 4)
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 8, weight: .semibold)).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 8)
            .frame(minWidth: minWidth, minHeight: 24)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.primary.opacity(0.08)))
            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Color.primary.opacity(0.1), lineWidth: 0.5))
            .fixedSize()
        } menu: { dismiss in
            DropdownMenuList(entries: entries, minWidth: max(minWidth, 160), dismiss: dismiss)
        }
    }

    private var entries: [DropdownEntry] {
        var result: [DropdownEntry] = []
        for (i, option) in options.enumerated() {
            result.append(.item(option.title, checked: option.value == selection) { selection = option.value })
            if separatorsAfter.contains(i) && i < options.count - 1 { result.append(.separator) }
        }
        return result
    }
}
