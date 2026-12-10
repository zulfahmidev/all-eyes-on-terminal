import AEOTCore
import AppKit
import SwiftUI

/// One AEOT window: tab sidebar on the left, the selected terminal on the right.
struct MainWindowView: View {
    /// Created once in `onAppear`. A `@State` initial-value expression would run on every
    /// re-creation of this struct, spawning shells for stores SwiftUI then throws away.
    @State private var store: TabStore?
    /// The right panel (tab name, environment, source control…), shown by default.
    @AppStorage(RightPanelMode.storageKey) private var panelRaw = RightPanelMode.tab.rawValue
    @AppStorage("sidebarVisible") private var showSidebar = true
    /// Full screen is always opaque (no transparency or blur).
    @State private var isFullScreen = false
    @AppStorage("sidebarWidth") private var sidebarWidth: Double = 210
    @AppStorage("inspectorWidth") private var inspectorWidth: Double = 320
    @AppStorage(AppPanel.settingsWidthKey) private var settingsWidth = AppPanel.settingsDefaultWidth
    @Environment(\.colorScheme) private var colorScheme
    private let settings = AppSettings.shared
    @Environment(\.openWindow) private var openWindow

    private var palette: TerminalPalette { .forDarkMode(colorScheme == .dark) }

    var body: some View {
        Group {
            if let store {
                window(store)
            } else {
                Color.clear
            }
        }
        .frame(minWidth: 640, minHeight: 400)
        .onAppear {
            guard store == nil else { return }
            if let workspace = AppWorkspaces.takePendingOpen() {
                store = TabStore(workspace: workspace)
            } else if let window = AppSession.takeRestoreWindow() {
                store = TabStore(restoring: window)
                // The last session had more windows: each new one reopens the next. Checked
                // again a moment later: windows macOS restores by itself take theirs first,
                // and no extra window is opened for them.
                if AppSession.hasQueuedWindows {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                        if AppSession.hasQueuedWindows { openWindow(id: AEOTApp.mainWindowID) }
                    }
                }
            } else {
                store = TabStore()
            }
        }
    }

    private func window(_ store: TabStore) -> some View {
        VStack(spacing: 0) {
            // A thin bar across the window holding only the window buttons (like Warp).
            WindowButtonsBar(title: store.workspaceName ?? "AEOT", window: { [weak store] in store?.window })
                // On top: the sidebar's list scrolls under the title bar area and would
                // otherwise take the clicks meant for the window buttons.
                .zIndex(1)
            HStack(spacing: 0) {
                if showSidebar {
                    SidebarView(store: store)
                        .scrollContentBackground(.hidden)
                        .frame(width: sidebarWidth)
                        // Stay inside the column (don't tint the top bar above it).
                        .background(Color(nsColor: palette.sidebarTint), ignoresSafeAreaEdges: [])
                    ResizeHandle(width: $sidebarWidth, range: 170...320, growsToTheRight: true)
                }
                VStack(spacing: 0) {
                    TerminalHeader(session: store.selectedSession, showSidebar: $showSidebar, panelRaw: $panelRaw)
                        .zIndex(1)  // an icon's name bubble hangs over the terminal below
                Group {
                    if let session = store.selectedSession {
                        TerminalPane(session: session)
                            .id(session.id)
                            .overlay(alignment: .top) {
                                if let pending = store.pendingReplace {
                                    WorkspaceReplaceBanner(store: store, pending: pending) {
                                        switch pending {
                                        case .workspace(let workspace): AppWorkspaces.openInNewWindow(workspace, openWindow: openWindow)
                                        case .fresh: openWindow(id: AEOTApp.mainWindowID)
                                        }
                                    }
                                    .transition(.move(edge: .top).combined(with: .opacity))
                                }
                            }
                            .animation(.easeOut(duration: 0.15), value: store.pendingReplace?.key)
                    } else {
                        Color.clear
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                switch RightPanelMode(rawValue: panelRaw) ?? .tab {
                case .tab:
                    if let session = store.selectedSession {
                        ResizeHandle(width: $inspectorWidth, range: 280...460, growsToTheRight: false)
                        EnvironmentInspector(session: session)
                            .frame(width: inspectorWidth)
                    }
                case .settings:
                    // Settings belongs to no tab: shown even when the window has none.
                    ResizeHandle(width: $settingsWidth, range: AppPanel.settingsWidthRange, growsToTheRight: false)
                    SettingsPanel(settings: settings)
                        .frame(width: settingsWidth)
                case .closed:
                    EmptyView()
                }
            }
        }
        // The top bar sits in the (transparent) title bar, next to the window buttons.
        .ignoresSafeArea(.container, edges: .top)
        .frame(minWidth: 640, minHeight: 400)
        // Default-styled buttons: pointer cursor + a touch brighter on hover.
        .buttonStyle(HoverDefaultButtonStyle())
        .background(windowBackground)
        .background(FullScreenReader(isFullScreen: $isFullScreen))
        .background(WindowConfigurator { window in
            store.window = window
            store.onLastTabClosed = { [weak window] in window?.close() }
        })
        .onAppear {
            AppSettings.applyTheme(settings.theme)
            store.apply(palette: palette)
        }
        .onChange(of: settings.theme) { AppSettings.applyTheme(settings.theme) }
        .onChange(of: colorScheme) { store.apply(palette: palette) }
        .onDisappear {
            AppSession.windowClosing(store)
            store.terminateAll()
        }
        .onAppear {
            #if DEBUG
            DebugDriver.currentStore = { [weak store] in TabStore.active ?? store }
            DebugDriver.openWindowAction = openWindow
            DebugDriver.startIfRequested()
            #endif
        }
    }

    /// Blur (optional) under the theme background at the chosen transparency.
    private var windowBackground: some View {
        ZStack {
            if settings.blurEnabled && !isFullScreen {
                BehindWindowBlur(style: settings.blurStyle)
                // Dark blur: dim the frosted material itself, so the window stays deep even
                // when very transparent (Warp-like).
                if settings.blurStyle == .dark { Color.black.opacity(0.45) }
            }
            Color(nsColor: NSColor(hex: settings.backgroundHex(isDark: colorScheme == .dark)))
                .opacity(isFullScreen ? 1 : 1 - settings.transparency)
        }
        .ignoresSafeArea()
    }
}



/// Inline warning before a workspace (or Workspace → New Workspace) replaces this
/// window's tabs.
struct WorkspaceReplaceBanner: View {
    let store: TabStore
    let pending: PendingReplace
    let openInNewWindow: () -> Void

    private var title: String {
        switch pending {
        case .workspace(let workspace): "Open \u{201C}\(workspace.name)\u{201D} in this window?"
        case .fresh: "Start a new workspace in this window?"
        }
    }

    private var detail: String {
        WorkspaceOpenPolicy.replaceDetail(tabCount: store.orderedSessions.count, runningCount: store.runningCount)
            + " " + WorkspaceOpenPolicy.saveNote(workspaceName: store.workspaceName, autosave: AppWorkspaces.autosaveEnabled)
    }

    private func replace() {
        store.pendingReplace = nil
        switch pending {
        case .workspace(let workspace): store.load(workspace)
        case .fresh: store.startFresh()
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 18))
                .foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                Text(detail)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 8) {
                    Spacer()
                    Button("Cancel") { store.pendingReplace = nil }
                        .keyboardShortcut(.cancelAction)
                    Button(pending == .fresh ? "New Window" : "Open in New Window") {
                        store.pendingReplace = nil
                        openInNewWindow()
                    }
                    Button("Replace Tabs", role: .destructive) { replace() }
                    .buttonStyle(.borderedProminent).pointerOnHover()
                    .tint(.red)
                }
                .controlSize(.regular)
                .padding(.top, 6)
            }
        }
        .padding(14)
        .frame(maxWidth: 560)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.regularMaterial))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.primary.opacity(0.1)))
        .shadow(color: .black.opacity(0.25), radius: 16, y: 6)
        .padding(.top, 12)
        .padding(.horizontal, 16)
    }
}

/// The thin bar at the top of the window: only the close / minimize / zoom buttons (it
/// moves the window like a title bar). Hidden in full screen, where macOS has no buttons.
private struct WindowButtonsBar: View {
    /// The workspace's name (or "AEOT"), centred like a window title.
    let title: String
    /// The window the bar belongs to (for its buttons).
    let window: () -> NSWindow?
    @State private var isFullScreen = false
    @Environment(\.colorScheme) private var colorScheme
    static let height: CGFloat = 28

    /// One colour across the whole bar: darker in the dark theme, whiter in the light one.
    private var barColor: Color {
        colorScheme == .dark ? Color.black.opacity(0.3) : Color.white.opacity(0.6)
    }

    var body: some View {
        WindowDragArea()
            .overlay {
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .padding(.horizontal, 90)
                    .allowsHitTesting(false)
            }
            .overlay(alignment: .leading) {
                // Full screen shows just the name (macOS has no window buttons there).
                if !isFullScreen {
                    WindowControls(window: window).padding(.leading, 10)
                }
            }
            .frame(height: Self.height)
            .background(barColor, ignoresSafeAreaEdges: [])
            .overlay(alignment: .bottom) { Rectangle().fill(Color.primary.opacity(0.1)).frame(height: 1) }
            .background(FullScreenReader(isFullScreen: $isFullScreen))
            // Full screen: macOS shows its own title bar when the pointer reaches the top of the
            // screen; its buttons must be there. In a window, AEOT's smaller ones replace them.
            .onChange(of: isFullScreen) { WindowControls.setSystemButtons(hidden: !isFullScreen, of: window()) }
    }
}

/// Small close / minimize / full-screen buttons drawn by AEOT (the system ones can't be
/// resized, so they are hidden). Grey while the window is inactive; symbols on hover.
private struct WindowControls: View {
    let window: () -> NSWindow?
    @State private var hovering = false
    @State private var isKey = true

    static let diameter: CGFloat = 11

    static func setSystemButtons(hidden: Bool, of window: NSWindow?) {
        for kind in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            window?.standardWindowButton(kind)?.isHidden = hidden
        }
    }

    var body: some View {
        HStack(spacing: 2) {
            button(color: Color(red: 1, green: 0.373, blue: 0.341), symbol: "xmark", help: "Close") { window()?.performClose(nil) }
            button(color: Color(red: 0.996, green: 0.737, blue: 0.180), symbol: "minus", help: "Minimize") { window()?.miniaturize(nil) }
            button(color: Color(red: 0.157, green: 0.784, blue: 0.251), symbol: "arrow.up.left.and.arrow.down.right",
                   help: "Enter Full Screen (\u{2325}-click to zoom)") {
                if NSEvent.modifierFlags.contains(.option) { window()?.performZoom(nil) } else { window()?.toggleFullScreen(nil) }
            }
        }
        .onHover { hovering = $0 }
        .background(KeyWindowReader(isKey: $isKey))
        .onAppear { DispatchQueue.main.async { Self.setSystemButtons(hidden: true, of: window()) } }
    }

    private func button(color: Color, symbol: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Circle()
                .fill(isKey || hovering ? color : Color.primary.opacity(0.22))
                .overlay(Circle().strokeBorder(Color.black.opacity(0.12), lineWidth: 0.5))
                .overlay {
                    if hovering {
                        Image(systemName: symbol)
                            .font(.system(size: 6.5, weight: .heavy))
                            .foregroundStyle(Color.black.opacity(0.55))
                    }
                }
                .frame(width: Self.diameter, height: Self.diameter)
                .frame(width: Self.diameter + 5, height: Self.diameter + 7)
                .contentShape(Rectangle())
        }
        .buttonStyle(.hoverPlainNoHighlight)
        .help(help)
    }
}

/// Tracks whether the hosting window is the key window.
private struct KeyWindowReader: NSViewRepresentable {
    @Binding var isKey: Bool

    final class Coordinator {
        var observers: [NSObjectProtocol] = []
        deinit { observers.forEach(NotificationCenter.default.removeObserver) }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async { [weak view] in
            guard let window = view?.window else { return }
            isKey = window.isKeyWindow
            let center = NotificationCenter.default
            context.coordinator.observers = [
                center.addObserver(forName: NSWindow.didBecomeKeyNotification, object: window, queue: .main) { _ in isKey = true },
                center.addObserver(forName: NSWindow.didResignKeyNotification, object: window, queue: .main) { _ in isKey = false },
            ]
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {}
}

/// The terminal column's header: the tab-list toggle, the tab's folder, and the right
/// panel's two icons (Tab Panel, Settings). As tall as the sidebar's search row and the
/// panel's icons, so the three line up.
private struct TerminalHeader: View {
    let session: TerminalSession?
    @Binding var showSidebar: Bool
    @Binding var panelRaw: String

    private var mode: RightPanelMode { RightPanelMode(rawValue: panelRaw) ?? .tab }
    /// The panel icon under the pointer, and the one whose name bubble is shown.
    @State private var hovered: RightPanelMode?
    @State private var tooltip: RightPanelMode?

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Button {
                    withAnimation(.easeOut(duration: 0.15)) { showSidebar.toggle() }
                } label: {
                    Image(systemName: "sidebar.left")
                        .font(.system(size: 13))
                        .foregroundStyle(showSidebar ? Color.accentColor : .secondary)
                        .frame(width: 28, height: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.hoverPlain)
                .help(showSidebar ? "Hide the tab list (\u{2303}\u{2318}S)" : "Show the tab list (\u{2303}\u{2318}S)")
                if let session {
                    Text(session.displayPath)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.head)
                }
                Spacer(minLength: 0)
                panelButton(.tab, icon: "wrench.and.screwdriver", name: "Tab Panel", shortcut: "\u{2325}\u{2318}I")
                panelButton(.settings, icon: "gearshape", name: "Settings", shortcut: "\u{2318},")
            }
            .padding(.horizontal, 10)
            .frame(height: PaneHeader.height)
            Divider()
        }
    }
}

extension TerminalHeader {
    /// One of the right panel's icons: accent while its mode is shown; a click shows it, or
    /// closes the panel when it is already shown. Resting the pointer on it shows its name and
    /// shortcut in a bubble (like the panel's own icons), right-aligned so it stays in the window.
    private func panelButton(_ button: RightPanelMode, icon: String, name: String, shortcut: String) -> some View {
        let active = mode == button
        return Button {
            withAnimation(.easeOut(duration: 0.15)) { panelRaw = mode.pressing(button).rawValue }
        } label: {
            Image(systemName: icon)
                .font(.system(size: 13))
                .foregroundStyle(active ? Color.accentColor : .secondary)
                .frame(width: 28, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(.hoverPlain)
        .onHover { inside in hover(inside ? button : nil) }
        .overlay(alignment: .bottomTrailing) {
            if tooltip == button {
                Color.clear.frame(width: 28, height: 0).overlay(alignment: .topTrailing) {
                    TabNameTip(text: "\(name)  \(shortcut)").padding(.top, 4)
                }
            }
        }
        #if DEBUG
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("aeot.debug.hoverHeader"))) { note in
            tooltip = (note.object as? String).flatMap(RightPanelMode.init(rawValue:))
        }
        #endif
    }

    /// The name shows after the pointer rests a moment (at once when moving between icons).
    private func hover(_ button: RightPanelMode?) {
        hovered = button
        guard let button else { tooltip = nil; return }
        if tooltip != nil { tooltip = button; return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            if hovered == button { tooltip = button }
        }
    }
}

/// A divider that can be dragged to resize the column next to it.
private struct ResizeHandle: View {
    @Binding var width: Double
    let range: ClosedRange<Double>
    /// true: the column is on the left of the handle (dragging right makes it wider).
    let growsToTheRight: Bool
    @State private var start: Double?

    var body: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.1))
            .frame(width: 1)
            .overlay {
                Color.clear
                    .frame(width: 7)
                    .contentShape(Rectangle())
                    .onHover { inside in if inside { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() } }
                    .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global)
                        .onChanged { value in
                            let base = start ?? width
                            if start == nil { start = width }
                            let delta = growsToTheRight ? value.translation.width : -value.translation.width
                            width = min(max(base + delta, range.lowerBound), range.upperBound)
                        }
                        .onEnded { _ in start = nil })
            }
    }
}

/// Lets the custom top bar move the window (and zoom it on double-click), like a title bar.
struct WindowDragArea: NSViewRepresentable {
    final class DragView: NSView {
        override var mouseDownCanMoveWindow: Bool { true }
        override func mouseDown(with event: NSEvent) {
            if event.clickCount == 2 {
                window?.performZoom(nil)
            } else {
                window?.performDrag(with: event)
            }
        }
    }

    func makeNSView(context: Context) -> NSView { DragView() }
    func updateNSView(_ nsView: NSView, context: Context) {}
}

/// Tracks whether the hosting window is in full screen.
private struct FullScreenReader: NSViewRepresentable {
    @Binding var isFullScreen: Bool

    final class Coordinator {
        var observers: [NSObjectProtocol] = []
        deinit { observers.forEach(NotificationCenter.default.removeObserver) }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async { [weak view] in
            guard let window = view?.window else { return }
            isFullScreen = window.styleMask.contains(.fullScreen)
            let center = NotificationCenter.default
            context.coordinator.observers = [
                center.addObserver(forName: NSWindow.willEnterFullScreenNotification, object: window, queue: .main) { _ in
                    isFullScreen = true
                },
                center.addObserver(forName: NSWindow.willExitFullScreenNotification, object: window, queue: .main) { _ in
                    isFullScreen = false
                },
            ]
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {}
}
