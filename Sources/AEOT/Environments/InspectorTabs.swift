import AEOTCore
import SwiftUI

/// Pages of the tab inspector (right panel).
enum InspectorTab: String, CaseIterable, Identifiable {
    case general, environment, sourceControl, graph, aliases, ai, notes

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: "General"
        case .environment: "Environment"
        case .sourceControl: "Source Control"
        case .graph: "Graph"
        case .aliases: "Aliases"
        case .ai: "AI"
        case .notes: "Notes"
        }
    }

    var icon: String {
        switch self {
        case .general: "info.circle"
        case .environment: "list.bullet.rectangle"
        case .sourceControl: "arrow.triangle.branch"
        case .graph: "point.3.connected.trianglepath.dotted"
        case .aliases: "text.word.spacing"
        case .ai: "sparkles"
        case .notes: "note.text"
        }
    }
}

/// The top rows of the tab search, the terminal header and the panel's icons share this
/// height so they line up.
enum PaneHeader {
    static let height: CGFloat = 36
}

/// Icon tabs at the top of the inspector, like Xcode's. The first few are shown; the rest
/// are in a ⋮ menu, and a page picked there takes the last shown slot. Hovering an icon
/// shows its name.
struct InspectorTabBar: View {
    @Binding var selection: String
    /// Smaller, for the window's top bar.
    var compact = false
    /// The icons' order; drag an icon onto another to move it (remembered).
    @AppStorage("inspectorTabOrder") private var orderRaw = ""
    /// The icon being dragged, how far it is from its current slot, and one slot's width.
    @State private var dragging: String?
    @State private var dragOffset: CGFloat = 0
    @State private var dragBase: CGFloat = 0
    @State private var slotWidth: CGFloat = 40
    /// The icon under the pointer, and the one whose name is shown (after a short delay).
    @State private var hovered: String?
    @State private var tooltip: String?

    static let visibleCount = 4
    private static let allRaw = InspectorTab.allCases.map(\.rawValue)
    private var orderedRaw: [String] { ItemOrder.resolve(stored: orderRaw, all: Self.allRaw) }
    private var ordered: [InspectorTab] { orderedRaw.compactMap(InspectorTab.init(rawValue:)) }

    var body: some View {
        let tabs = ordered
        HStack(spacing: 2) {
            ForEach(tabs.prefix(Self.visibleCount)) { tab in
                let selected = tab.rawValue == selection
                Button { selection = tab.rawValue } label: {
                    Image(systemName: tab.icon)
                        .font(.system(size: compact ? 12 : 13, weight: selected ? .semibold : .regular))
                        .foregroundStyle(selected ? Color.accentColor : .secondary)
                        .frame(maxWidth: .infinity, minHeight: compact ? 22 : 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.hoverPlain)
                .onHover { inside in hover(inside ? tab.rawValue : nil) }
                .overlay(alignment: .bottom) {
                    if tooltip == tab.rawValue {
                        // A zero-height anchor under the icon; the bubble hangs below it.
                        Color.clear.frame(height: 0).overlay(alignment: .top) {
                            TabNameTip(text: tab.title).padding(.top, 4)
                        }
                    }
                }
                // Drag an icon sideways to move it: it follows the pointer and the others make room.
                .offset(x: dragging == tab.rawValue ? dragOffset : 0)
                .zIndex(dragging == tab.rawValue ? 1 : 0)
                .background(GeometryReader { g in
                    Color.clear.onAppear { slotWidth = g.size.width + 2 }.onChange(of: g.size.width) { slotWidth = g.size.width + 2 }
                })
                .simultaneousGesture(
                    DragGesture(minimumDistance: 6, coordinateSpace: .global)
                        .onChanged { drag(tab.rawValue, by: $0.translation.width) }
                        .onEnded { _ in endDrag() }
                )
            }
            if tabs.count > Self.visibleCount {
                DropdownButton(help: "More pages") {
                    VStack(spacing: 2) {
                        ForEach(0..<3, id: \.self) { _ in Circle().frame(width: 2.5, height: 2.5) }
                    }
                    .foregroundStyle(.secondary)
                    .frame(width: 26, height: compact ? 22 : 28)
                    .contentShape(Rectangle())
                } menu: { dismiss in
                    DropdownMenuList(entries: tabs.dropFirst(Self.visibleCount).map { tab in
                        DropdownEntry.item(tab.title, icon: tab.icon) { select(fromMenu: tab.rawValue) }
                    }, minWidth: 170, dismiss: dismiss)
                }
            }
        }
        .padding(.horizontal, 8)
        .frame(height: compact ? nil : PaneHeader.height)
        // A page opened elsewhere (e.g. Ask AI) while it is in the menu moves into view.
        .onAppear { promoteSelection() }
        .onChange(of: selection) { promoteSelection() }
        .contextMenu {
            Button("Reset Order") { withAnimation(.easeOut(duration: 0.15)) { orderRaw = "" } }
                .disabled(orderRaw.isEmpty)
        }
        #if DEBUG
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("aeot.debug.hoverInspectorTab"))) { note in
            tooltip = note.object as? String
        }
        // dragtab:<page>:<points>  drags an icon sideways in small steps, as the gesture would.
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("aeot.debug.dragTab"))) { note in
            guard let (raw, dx) = note.object as? (String, CGFloat) else { return }
            let steps = 12
            for i in 1...steps { drag(raw, by: dx * CGFloat(i) / CGFloat(steps)) }
            endDrag()
        }
        #endif
    }

    /// Moves the dragged icon one slot at a time as the pointer passes half of the next one.
    private func drag(_ raw: String, by translation: CGFloat) {
        if dragging != raw { dragging = raw; dragBase = 0; tooltip = nil }
        var offset = translation - dragBase
        let order = orderedRaw
        guard let index = order.firstIndex(of: raw), slotWidth > 0 else { return }
        let step = offset > slotWidth / 2 ? 1 : (offset < -slotWidth / 2 ? -1 : 0)
        let target = index + step
        if step != 0, target >= 0, target < min(Self.visibleCount, order.count) {
            withAnimation(.easeOut(duration: 0.12)) {
                orderRaw = ItemOrder.storage(ItemOrder.move(raw, onto: order[target], in: order))
            }
            dragBase += CGFloat(step) * slotWidth
            offset = translation - dragBase
        }
        dragOffset = offset
    }

    private func endDrag() {
        withAnimation(.easeOut(duration: 0.12)) { dragOffset = 0 }
        dragging = nil
        dragBase = 0
    }

    private func select(fromMenu raw: String) {
        withAnimation(.easeOut(duration: 0.15)) {
            orderRaw = ItemOrder.storage(ItemOrder.promote(raw, visible: Self.visibleCount, in: orderedRaw))
        }
        selection = raw
    }

    private func promoteSelection() {
        let order = orderedRaw
        guard let i = order.firstIndex(of: selection), i >= Self.visibleCount else { return }
        orderRaw = ItemOrder.storage(ItemOrder.promote(selection, visible: Self.visibleCount, in: order))
    }

    /// The name shows after the pointer rests on an icon for a moment, and hides on leaving.
    private func hover(_ raw: String?) {
        hovered = raw
        guard dragging == nil else { tooltip = nil; return }
        guard let raw else { tooltip = nil; return }
        if tooltip != nil { tooltip = raw; return }  // moving along the bar: show at once
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            if hovered == raw { tooltip = raw }
        }
    }
}

/// The page's name under its icon (a small bubble, quicker than the system tooltip).
struct TabNameTip: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .medium))
            .fixedSize()
            .padding(.horizontal, 8).padding(.vertical, 4)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(.regularMaterial))
            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Color.primary.opacity(0.12)))
            .shadow(color: .black.opacity(0.25), radius: 6, y: 2)
            .allowsHitTesting(false)
            .transition(.opacity)
    }
}

/// Placeholder for inspector pages that come later.
struct ComingSoon: View {
    let title: String
    let detail: String

    var body: some View {
        VStack(spacing: 6) {
            Text(title).font(.headline)
            Text(detail).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
            Text("Coming soon").font(.caption).foregroundStyle(.tertiary).padding(.top, 4)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
