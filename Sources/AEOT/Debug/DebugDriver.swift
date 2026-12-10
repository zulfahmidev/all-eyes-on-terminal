#if DEBUG
import AppKit
import AEOTCore
import SwiftUI

/// Debug-only scripted driver, enabled with AEOT_DEBUG_SCRIPT=<file>. Lets the app be
/// exercised and screenshotted without accessibility or screen-recording permission.
///
/// Script lines: `type:<text>`, `enter`, `shiftenter`, `up`, `down`, `ctrl:<c|d|l>`,
/// `click:<utf16 offset>` (place caret), `raw:<text>` (send to PTY), `wait:<seconds>`,
/// `log`, `snap:<png path>`, `settings` / `panel:<closed|tab|settings>` / `page:<settings page>`,
/// `quit` (puts the panel preferences back first).
@MainActor
enum DebugDriver {
    static var currentStore: (() -> TabStore?)?
    static var openWindowAction: OpenWindowAction?
    /// Answers for name prompts, consumed in order (set with `answer:<text>`).
    private static var promptAnswers: [String] = []
    private static var importPaths: [String] = []
    /// True only while a debug script drives the app (it skips confirmations).
    static var isRunning: Bool { scriptLoaded }
    static func nextImportPath() -> String? { importPaths.isEmpty ? nil : importPaths.removeFirst() }
    private static var exportPaths: [String] = []
    static func nextExportPath() -> String? { exportPaths.isEmpty ? nil : exportPaths.removeFirst() }
    static func nextPromptAnswer() -> String? { promptAnswers.isEmpty ? nil : promptAnswers.removeFirst() }
    private static var started = false
    private static var scriptLoaded = false

    static func startIfRequested() {
        guard !started else { return }
        started = true
        guard let path = ProcessInfo.processInfo.environment["AEOT_DEBUG_SCRIPT"],
              let text = try? String(contentsOfFile: path, encoding: .utf8) else { return }
        let lines = text.split(separator: "\n").map(String.init)
        scriptLoaded = true
        savePreferences()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { run(lines[...]) }
    }

    private static func run(_ lines: ArraySlice<String>) {
        guard let line = lines.first else { return }
        let rest = lines.dropFirst()
        var delay = 0.15
        let store = currentStore?()
        let session = store?.selectedSession
        let tv = session?.inputTextView
        let (cmd, arg) = split(line)
        switch cmd {
        case "type": tv?.insertText(arg, replacementRange: tv?.selectedRange() ?? NSRange())
        case "enter": tv?.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        case "shiftenter": tv?.doCommand(by: #selector(NSResponder.insertLineBreak(_:)))
        case "up": tv?.doCommand(by: #selector(NSResponder.moveUp(_:)))
        case "down": tv?.doCommand(by: #selector(NSResponder.moveDown(_:)))
        case "click": tv?.setSelectedRange(NSRange(location: Int(arg) ?? 0, length: 0))
        case "ctrl":
            if let window = tv?.window, let ev = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .control,
                timestamp: 0, windowNumber: window.windowNumber, context: nil,
                characters: String(UnicodeScalar(UInt8(arg.utf8.first! & 0x1f))), charactersIgnoringModifiers: arg,
                isARepeat: false, keyCode: 0) {
                tv?.keyDown(with: ev)
            }
        case "raw": session?.send(Array(arg.replacingOccurrences(of: "\\r", with: "\r").replacingOccurrences(of: "\\e", with: "\u{1b}").utf8))
        case "cmd", "ctrltab", "ctrlshifttab":
            sendKeyEvent(cmd == "cmd" ? arg : "\t",
                         flags: cmd == "cmd" ? .command : (cmd == "ctrltab" ? .control : [.control, .shift]),
                         keyCode: cmd == "cmd" ? 0 : 48)
        case "openchip":
            NotificationCenter.default.post(name: Notification.Name("aeot.debug.openChip"), object: arg)
            delay = 0.8
        case "ddinfo":
            print("[driver] dropdown \(DropdownController.shared.debugDescription) branches=\(session?.branches ?? []) branch=\(session?.branch ?? "-")")
        case "opendropdown":
            // Opens the dropdown button whose help text is arg.
            NotificationCenter.default.post(name: Notification.Name("aeot.debug.openDropdown"), object: arg)
            delay = 0.8
        case "popsearch":
            // Types into the open chip picker's search field.
            if let pop = NSApp.windows.first(where: { $0.isVisible && String(describing: type(of: $0)).contains("Popover") }),
               let field = findAnyField(in: pop.contentView) {
                pop.makeFirstResponder(field)
                for ch in arg {
                    if let ev = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                                 windowNumber: pop.windowNumber, context: nil, characters: String(ch),
                                                 charactersIgnoringModifiers: String(ch), isARepeat: false, keyCode: 0) {
                        pop.sendEvent(ev)
                    }
                }
            } else { print("[driver] no popover") }
            delay = 0.5
        case "sendctrl":
            // A real ⌃<key> press delivered through the app (wherever focus is).
            let ch = Character(arg)
            if let window = NSApp.keyWindow ?? session?.terminalView.window,
               let code = ch.asciiValue,
               let ev = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .control, timestamp: 0,
                                         windowNumber: window.windowNumber, context: nil,
                                         characters: String(UnicodeScalar(code & 0x1f)), charactersIgnoringModifiers: arg,
                                         isARepeat: false, keyCode: 8) {
                NSApp.sendEvent(ev)
            }
        case "tabalias":
            // tabalias:name=command (tab only / override)
            if let s = session, let eq = arg.firstIndex(of: "=") {
                var a = s.aliases
                a.override(EnvVariable(name: String(arg[..<eq]), values: [String(arg[arg.index(after: eq)...])]), isValid: AliasName.isValid)
                s.aliases = a
            }
        case "tabaliasreset":
            if let s = session { var a = s.aliases; a.reset(arg); s.aliases = a }
        case "globalalias":
            // globalalias:Set:name=cmd,name2=cmd2  creates the set and makes the tab inherit it
            let parts = arg.split(separator: ":", maxSplits: 1).map(String.init)
            if parts.count == 2, let s = session {
                let vars = parts[1].split(separator: ",").compactMap { kv -> EnvVariable? in
                    let p = kv.split(separator: "=", maxSplits: 1).map(String.init)
                    return p.count == 2 ? EnvVariable(name: p[0], values: [p[1]]) : nil
                }
                if let created = try? AppAliases.store.create(name: parts[0], variables: vars) {
                    var a = s.aliases; a.inheritsFrom = created.id; s.aliases = a
                }
            }
        case "gcompare":
            session?.graph.compareBranch = arg; delay = 1.5
        case "gselect":
            if let g = session?.graph, let c = g.onlyInOther.first(where: { $0.subject == arg }) { g.selected.insert(c.hash) }
        case "gpick":
            session?.graph.cherryPickSelected(); delay = 1.5
        case "gmerge":
            session?.graph.mergeCompareBranch(); delay = 1.5
        case "grevert":
            if let g = session?.graph, let c = (g.onlyInCurrent + g.history).first(where: { $0.subject == arg }) { g.revert(c) }
            delay = 1.5
        case "gabort":
            session?.graph.abortOperation(); delay = 1.5
        case "grefresh":
            session?.graph.refresh(); delay = 1.2
        case "gstate":
            if let g = session?.graph {
                print("[driver] graph current=\(g.currentBranch ?? "-") compare=\(g.compareBranch ?? "-") other=\(g.onlyInOther.map(\.subject)) mine=\(g.onlyInCurrent.map(\.subject)) op=\(g.operation.map(\.title) ?? "-")")
            }
        case "inspectortab":
            UserDefaults.standard.set(arg, forKey: "inspectorTab")
        case "scstatus":
            if let m = session?.sourceControl, let st = m.status {
                print("[driver] sc branch=\(st.branch ?? "-") staged=\(st.staged.map(\.path)) changes=\(st.unstaged.map(\.path)) untracked=\(st.untracked.map(\.path)) error=\(m.lastError ?? "-")")
            } else { print("[driver] sc repo=\(String(describing: session?.sourceControl.isRepository))") }
        case "scstage":
            session?.sourceControl.stage([arg]); delay = 1
        case "scunstage":
            session?.sourceControl.unstage([arg]); delay = 1
        case "scdiscard":
            if let m = session?.sourceControl, let c = m.status.map({ $0.unstaged + $0.untracked })?.first(where: { $0.path == arg }) { m.discard([c]) }
            delay = 1
        case "sccommit":
            session?.sourceControl.commitMessage = arg; session?.sourceControl.commit(); delay = 1.2
        case "suggest":
            print("[driver] box=\(tv?.string.debugDescription ?? "-") suggestion=\(tv?.suggestionSuffix.debugDescription ?? "-")")
        case "pathcheck":
            if let s = session, let dir = s.currentDirectory {
                print("[driver] pathcheck \(arg.debugDescription) session=\(s.suggestion(for: arg).debugDescription) history=\(AppHistory.history.suggestion(for: arg, directory: dir).debugDescription) atPrompt=\(s.atPrompt)")
            }
        case "tabkey":
            tv?.doCommand(by: #selector(NSResponder.insertTab(_:)))
        case "clearbox":
            tv?.string = ""
            tv?.didChangeText()  // as when the user deletes the text
        case "selectfirst":
            store?.select(index: 0)
        case "newtab":
            store?.newTab()
            delay = 0.8
        case "movetab":
            let p = arg.split(separator: ">").compactMap { Int($0) }
            if p.count == 2 { store?.drop(fromOffsets: IndexSet(integer: p[0]), toOffset: p[1]) }
        case "group":
            // group:<tab index> → into a new group (its name field opens)
            if let store, let i = Int(arg), store.list.ids.indices.contains(i) { store.moveToNewGroup(store.list.ids[i]) }
        case "grouptab":
            // grouptab:<tab index>><group index, or -1 for none>
            let p = arg.split(separator: ">").compactMap { Int($0) }
            if let store, p.count == 2, store.list.ids.indices.contains(p[0]) {
                let groups = store.grouping.groups
                store.move(store.list.ids[p[0]], toGroup: groups.indices.contains(p[1]) ? groups[p[1]].id : nil)
            }
        case "groupname":
            // groupname:<group index>=<name>
            let parts = arg.split(separator: "=", maxSplits: 1).map(String.init)
            if let store, parts.count == 2, let i = Int(parts[0]), store.grouping.groups.indices.contains(i) {
                _ = store.renameGroup(store.grouping.groups[i].id, to: parts[1])
                store.renamingGroup = nil
            }
        case "groupfold":
            if let store, let i = Int(arg), store.grouping.groups.indices.contains(i) { store.toggleGroup(store.grouping.groups[i].id) }
        case "ungroup":
            if let store, let i = Int(arg), store.grouping.groups.indices.contains(i) { store.ungroup(store.grouping.groups[i].id) }
        case "groupnewtab":
            if let store, let i = Int(arg), store.grouping.groups.indices.contains(i) { store.newTab(inGroup: store.grouping.groups[i].id) }
            delay = 0.8
        case "nexttab": store?.selectNext()
        case "prevtab": store?.selectPrevious()
        case "selectindex": if let i = Int(arg) { store?.select(index: i) }
        case "groups":
            if let store {
                let text = store.grouping.sections(store.list.ids).map { section in
                    let names = section.ids.compactMap { store.sessions[$0]?.title }.joined(separator: ",")
                    guard let g = section.group else { return "-[\(names)]" }
                    return "\(g.name)\(g.collapsed ? "(closed)" : "")[\(names)]"
                }
                print("[driver] groups \(text.joined(separator: " ")) selected=\(store.list.selected.flatMap { store.list.ids.firstIndex(of: $0) } ?? -1)")
            }
        case "tabs":
            if let store {
                print("[driver] tabs=\(store.orderedSessions.map(\.title)) selected=\(store.selectedSession?.title ?? "-") windows=\(NSApp.windows.filter(\.isVisible).count)")
            } else {
                print("[driver] tabs=none windows=\(NSApp.windows.filter(\.isVisible).count)")
            }
        case "menus":
            for top in NSApp.mainMenu?.items ?? [] {
                let items = top.submenu?.items.map { "\($0.title)[\($0.keyEquivalentModifierMask.contains(.command) ? "⌘" : "")\($0.keyEquivalent)]\($0.isEnabled ? "" : "(off)")" } ?? []
                print("[driver] menu \(top.title): \(items.joined(separator: ", "))")
            }
        case "set":
            let parts = arg.split(separator: "=").map(String.init)
            let settings = AppSettings.shared
            switch parts.first {
            case "theme": settings.theme = ThemeChoice(rawValue: parts[1]) ?? .system
            case "transparency": settings.transparency = Double(parts[1]) ?? 0
            case "blur": settings.blurEnabled = parts[1] == "true"
            case "background": settings.background = BackgroundStyle(rawValue: parts[1]) ?? .gray
            case "blurstyle": settings.blurStyle = BlurStyle(rawValue: parts[1]) ?? .light
            default: break
            }
            delay = 0.6
        case "settings":
            AppPanel.mode = .settings
            delay = 0.6
        case "settingscommand":
            // What Settings… (⌘,) does, then the panel mode and the windows on screen.
            if let open = openWindowAction { AppPanel.settingsCommand(openWindow: open) }
            delay = 1.5
        case "panelstate":
            let shown = TabStore.allStores.filter { !$0.isClosed && $0.window?.isVisible == true }.count
            print("[driver] panel=\(AppPanel.mode.rawValue) windowsShown=\(shown)")
        case "hoverheader":
            // hoverheader:<tab|settings>  shows a header icon's name bubble (empty: hides it).
            NotificationCenter.default.post(name: Notification.Name("aeot.debug.hoverHeader"), object: arg.isEmpty ? nil : arg)
        case "panelwidth":
            // panelwidth:<n>  the Settings panel's width (restored at quit).
            UserDefaults.standard.set(Double(arg) ?? AppPanel.settingsDefaultWidth, forKey: AppPanel.settingsWidthKey)
            delay = 0.4
        case "settingsstate":
            print("[driver] settings page=\(UserDefaults.standard.string(forKey: SettingsPage.storageKey) ?? "-") \(SettingsDebugState.current)")
        case "settingsnewform":
            NotificationCenter.default.post(name: Notification.Name("aeot.debug.settingsNewForm"), object: nil)
        case "settingsdelete":
            NotificationCenter.default.post(name: Notification.Name("aeot.debug.settingsDelete"), object: nil)
        case "esc":
            // A real Esc / Return key press (through key equivalents, unlike `enter`).
            sendKeyEvent("\u{1b}", flags: [], keyCode: 53)
        case "return":
            sendKeyEvent("\r", flags: [], keyCode: 36)
        case "panel":
            // panel:<closed|tab|settings>  the right panel's mode (restored at quit).
            AppPanel.mode = RightPanelMode(rawValue: arg) ?? .closed
            delay = 0.4
        case "focusnone":
            (NSApp.keyWindow ?? session?.terminalView.window)?.makeFirstResponder(nil)
        case "focusinput":
            if let tv { tv.window?.makeFirstResponder(tv) }
        case "focusterm":
            if let s = session { s.terminalView.window?.makeFirstResponder(s.terminalView) }
        case "focusblock":
            if let window = NSApp.keyWindow ?? session?.terminalView.window, let tv = findBlockText(in: window.contentView) {
                window.makeFirstResponder(tv)
                print("[driver] focused \(type(of: window.firstResponder!))")
            } else { print("[driver] no block text view") }
        case "selecttext":
            // Selects the first <n> characters of the newest block's output, as a drag would.
            if let window = NSApp.keyWindow ?? session?.terminalView.window,
               let tv = allBlockTexts(in: window.contentView).last as? BlockTextView {
                window.makeFirstResponder(tv)
                tv.setSelectedRange(NSRange(location: 0, length: min(Int(arg) ?? 1, tv.string.utf16.count)))
                print("[driver] selected \(tv.selectedRange().length)")
            } else { print("[driver] no block text view") }
        case "dragselect":
            // A real mouse drag over the newest block's first line (queued events).
            if let window = NSApp.keyWindow ?? session?.terminalView.window,
               let tv = allBlockTexts(in: window.contentView).last {
                let y = BlockOutputView.lineHeight / 2
                let points = stride(from: 1.0, through: Double(Int(arg) ?? 60), by: 10).map { tv.convert(NSPoint(x: $0, y: y), to: nil) }
                func post(_ type: NSEvent.EventType, _ p: NSPoint) {
                    if let ev = NSEvent.mouseEvent(with: type, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                   windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) {
                        NSApp.postEvent(ev, atStart: false)
                    }
                }
                for p in points.dropFirst() { post(.leftMouseDragged, p) }
                post(.leftMouseUp, points.last!)
                if let down = NSEvent.mouseEvent(with: .leftMouseDown, location: points[0], modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                 windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) {
                    tv.mouseDown(with: down)
                    print("[driver] after mouseDown: selection=\((tv as? NSTextView)?.selectedRange().length ?? -1) textKit2=\((tv as? NSTextView)?.textLayoutManager != nil) responder=\(window.firstResponder.map { String(describing: type(of: $0)) } ?? "-")")
                }
            }
            delay = 1
        case "scrollblocks":
            // scrollblocks:<points up from the bottom> scrolls the block list as a user would.
            if let window = NSApp.keyWindow ?? session?.terminalView.window,
               let scroll = allBlockTexts(in: window.contentView).last?.enclosingScrollView, let doc = scroll.documentView {
                let up = CGFloat(Double(arg) ?? 300)
                let clip = scroll.contentView
                let maxY = doc.frame.height - clip.bounds.height
                clip.scroll(to: NSPoint(x: 0, y: doc.isFlipped ? max(maxY - up, 0) : min(up, maxY)))
                scroll.reflectScrolledClipView(clip)
                NotificationCenter.default.post(name: Notification.Name("aeot.debug.userScrolled"), object: nil)
                print("[driver] scrolled flipped=\(doc.isFlipped) doc=\(Int(doc.frame.height)) visible=\(clip.bounds.debugDescription)")
            }
            delay = 0.5
        case "cmdclick":
            // cmdclick:<text>  ⌘-clicks the middle of <text> in the newest block that shows it.
            if let window = NSApp.keyWindow ?? session?.terminalView.window,
               let tv = allBlockTexts(in: window.contentView).compactMap({ $0 as? BlockTextView })
                   .last(where: { ($0.string as NSString).range(of: arg).location != NSNotFound }),
               let layout = tv.layoutManager, let container = tv.textContainer {
                let r = (tv.string as NSString).range(of: arg)
                let glyphs = layout.glyphRange(forCharacterRange: NSRange(location: r.location + r.length / 2, length: 1), actualCharacterRange: nil)
                let rect = layout.boundingRect(forGlyphRange: glyphs, in: container)
                let p = tv.convert(NSPoint(x: rect.midX, y: rect.midY), to: nil)
                if let ev = NSEvent.mouseEvent(with: .leftMouseDown, location: p, modifierFlags: .command, timestamp: ProcessInfo.processInfo.systemUptime,
                                               windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) {
                    NSApp.postEvent(NSEvent.mouseEvent(with: .leftMouseUp, location: p, modifierFlags: .command, timestamp: ProcessInfo.processInfo.systemUptime,
                                                       windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 0)!, atStart: false)
                    tv.mouseDown(with: ev)
                }
                print("[driver] cmdclick selected=\(session?.selectedBlockIDs ?? [])")
            } else { print("[driver] cmdclick: text not found") }
        case "insert":
            session?.insertCommand(arg.replacingOccurrences(of: "\\e", with: "\u{1b}").replacingOccurrences(of: "\\n", with: "\n"))
        case "filter":
            // filter:<query>[|invert]  filters the newest command block and opens its filter box.
            if let s = session, let b = s.blocks.last(where: { $0.command != nil }) {
                let parts = arg.components(separatedBy: "|")
                s.blockFilters[b.id] = LineFilter(query: parts[0], invert: parts.count > 1)
                s.openFilterBlockID = b.id
            }
            delay = 0.6
        case "filterclose":
            session?.openFilterBlockID = nil
        case "pressbottom":
            // Like clicking "Scroll to bottom": a click in the list (seen by the scroll
            // monitor), then the jump.
            if let window = NSApp.keyWindow ?? session?.terminalView.window,
               let scroll = allBlockTexts(in: window.contentView).last?.enclosingScrollView {
                let p = scroll.convert(NSPoint(x: scroll.bounds.midX, y: scroll.bounds.maxY - 20), to: nil)
                for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                    if let ev = NSEvent.mouseEvent(with: type, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                   windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) {
                        NSApp.sendEvent(ev)
                    }
                }
            }
            NotificationCenter.default.post(name: Notification.Name("aeot.debug.jumpBottom"), object: nil)
            delay = 0.8
        case "note":
            session?.note = arg.replacingOccurrences(of: "\\n", with: "\n")
        case "hoverinspector":
            NotificationCenter.default.post(name: Notification.Name("aeot.debug.hoverInspectorTab"), object: arg.isEmpty ? nil : arg)
            delay = 0.4
        case "hittest":
            // hittest:<x>,<y>  which view gets a click at x,y (points from the window's top left).
            let parts = arg.split(separator: ",").compactMap { Double($0) }
            if parts.count == 2, let window = NSApp.keyWindow ?? session?.terminalView.window,
               let content = window.contentView, let frame = window.contentView?.superview ?? window.contentView {
                let p = NSPoint(x: parts[0], y: content.isFlipped ? parts[1] : content.bounds.height - parts[1])
                let hit = frame.hitTest(content.convert(p, to: frame.superview))
                print("[driver] hittest \(arg) → \(hit.map { String(describing: type(of: $0)) } ?? "nil")")
            }
        case "dragtab":
            let parts = arg.split(separator: ":")
            if parts.count == 2, let dx = Double(parts[1]) {
                NotificationCenter.default.post(name: Notification.Name("aeot.debug.dragTab"), object: (String(parts[0]), CGFloat(dx)))
            }
            delay = 0.5
        case "tabbar":
            print("[driver] tabbar order=\(UserDefaults.standard.string(forKey: "inspectorTabOrder") ?? "") selected=\(UserDefaults.standard.string(forKey: "inspectorTab") ?? "")")
        case "textcheck":
            // The newest block's text view shows exactly the block's lines.
            if let window = NSApp.keyWindow ?? session?.terminalView.window,
               let tv = allBlockTexts(in: window.contentView).last as? BlockTextView,
               let b = session?.blocks.last(where: { !$0.lines.isEmpty }) {
                let expected = b.lines.map { $0.map(\.text).joined() }.joined(separator: "\n")
                print("[driver] textcheck same=\(tv.string == expected) lines=\(b.lines.count) hidden=\(b.hiddenLineCount) viewLines=\(tv.string.split(separator: "\n", omittingEmptySubsequences: false).count) last=\(b.lines.last.map { $0.map(\.text).joined() } ?? "-")")
            }
        case "logstate":
            // Saved output of the current tab: counts only (never the text).
            if let s = session {
                let folder = AppTabLogs.store.folder(s.logID)
                let files = (try? FileManager.default.contentsOfDirectory(atPath: folder.path))?.filter { $0.hasSuffix(".json") && $0 != "index.json" } ?? []
                let stopped = s.blocks.compactMap(\.stopped).map(\.rawValue)
                print("[driver] logstate logID=\(s.logID) restored=\(s.lastRestoredBlockID.map { _ in s.blocks.filter { $0.id < 0 }.count } ?? 0) blocks=\(s.blocks.map(\.id)) files=\(files.count) index=\(FileManager.default.fileExists(atPath: folder.appendingPathComponent("index.json").path)) stopped=\(stopped)")
            }
        case "wslogs":
            // Per workspace: its tabs' log ids (short) and whether their folders exist.
            for ws in AppWorkspaces.store.workspaces {
                let ids = ws.tabs.map { t in t.logID.map { id in
                    let files = (try? FileManager.default.contentsOfDirectory(atPath: AppTabLogs.store.folder(id).path))?.count
                    return "\(id.uuidString.prefix(8)):\(files.map { "\($0) files" } ?? "none")"
                } ?? "nil" }
                print("[driver] wslogs \(ws.name) \(ids)")
            }
        case "wsdelete":
            if let ws = AppWorkspaces.store.workspaces.first(where: { $0.name == arg }) { AppWorkspaces.delete(ws) }
        case "alllogs":
            // Every open tab: restored count and stopped markers (counts only).
            for (w, tabs) in AppSession.openStores.enumerated() {
                for s in tabs.orderedSessions {
                    print("[driver] alllogs w\(w) restored=\(s.blocks.filter { $0.id < 0 }.count) blocks=\(s.blocks.count) stopped=\(s.blocks.compactMap(\.stopped).map(\.rawValue))")
                }
            }
        case "closewindow":
            let target = store?.window ?? NSApp.windows.last(where: { w in w.isVisible && TabStore.allStores.contains { $0.window === w } })
            print("[driver] closewindow found=\(target != nil) visible=\(NSApp.windows.filter(\.isVisible).count)")
            target?.close()
            delay = 1.5
        case "newwindow":
            openWindowAction?(id: AEOTApp.mainWindowID)
            delay = 1.5
        case "sessionfile":
            // Counts only: windows, tabs per window, workspace links.
            let s = AppSession.store.load()
            print("[driver] sessionfile windows=\(s?.windows.map { "\($0.tabs.count)\($0.workspaceID == nil ? "" : "ws")" } ?? []) stores=\(AppSession.openStores.map { $0.orderedSessions.count })")
        case "restoretab":
            if let id = UUID(uuidString: arg) { store?.newTab(logID: id) }
            delay = 1
        case "layoutcheck":
            // Every block text view: its frame height vs the height its text lays out to.
            if let window = NSApp.keyWindow ?? session?.terminalView.window {
                for case let tv as BlockTextView in allBlockTexts(in: window.contentView) {
                    guard let lm = tv.layoutManager, let tc = tv.textContainer else { continue }
                    lm.ensureLayout(for: tc)
                    let used = lm.usedRect(for: tc).height
                    let lines = tv.string.isEmpty ? 0 : tv.string.components(separatedBy: "\n").count
                    print("[driver] layoutcheck frame=\(tv.frame.height) used=\(used) lines=\(lines) ok=\(abs(used - tv.frame.height) < 1)")
                }
            }
        case "responder":
            let window = NSApp.keyWindow ?? session?.terminalView.window
            let sel = allBlockTexts(in: window?.contentView).compactMap { ($0 as? NSTextView)?.selectedRange().length }
            print("[driver] responder=\(window?.firstResponder.map { String(describing: type(of: $0)) } ?? "-") blockSelections=\(sel) selectedBlocks=\(session?.selectedBlockIDs ?? [])")
        case "copycheck":
            // Presses ⌘C and reports what was copied; the clipboard is restored afterwards.
            let pb = NSPasteboard.general
            let saved = pb.string(forType: .string)
            let before = pb.changeCount
            if arg == "action" {
                _ = (NSApp.keyWindow ?? session?.terminalView.window)?.firstResponder?.tryToPerform(#selector(NSText.copy(_:)), with: nil)
            } else {
                sendKeyEvent("c", flags: .command, keyCode: 8)
            }
            let copied = pb.changeCount != before ? pb.string(forType: .string) : nil
            let responder = (NSApp.keyWindow ?? session?.terminalView.window)?.firstResponder.map { String(describing: type(of: $0)) } ?? "-"
            print("[driver] copy(\(arg)) key=\(NSApp.keyWindow != nil) responder=\(responder) copied=\(copied.map { "\($0.count) chars \($0.prefix(20).debugDescription) newlines=\($0.filter { $0 == "\n" }.count) json=\((try? JSONSerialization.jsonObject(with: Data($0.utf8))) != nil)" } ?? "nothing")")
            pb.clearContents()
            if let saved { pb.setString(saved, forType: .string) }
        case "key":
            sendKeyEvent(arg, flags: [], keyCode: 0)
        case "branch":
            print("[driver] branch=\(session?.branch ?? "-")")
        case "page":
            SettingsPage.select(SettingsPage(rawValue: arg) ?? .preferences)
        case "rename":
            let parts = arg.split(separator: ">").map(String.init)
            if parts.count == 2, let ws = AppWorkspaces.store.workspaces.first(where: { $0.name == parts[0] }) {
                _ = AppWorkspaces.rename(ws, to: parts[1])
            }
        case "dup":
            if let ws = AppWorkspaces.store.workspaces.first(where: { $0.name == arg }) { AppWorkspaces.duplicate(ws) }
        case "tabname":
            session?.customName = arg.isEmpty ? nil : arg
        case "envset":
            // envset:NAME=v1|v2@index  (tab-only variable)
            if let s = session, let eq = arg.firstIndex(of: "=") {
                let name = String(arg[..<eq])
                var rest = String(arg[arg.index(after: eq)...])
                var sel = 0
                if let at = rest.lastIndex(of: "@") { sel = Int(rest[rest.index(after: at)...]) ?? 0; rest = String(rest[..<at]) }
                var env = s.environment
                env.override(EnvVariable(name: name, values: rest.split(separator: "|", omittingEmptySubsequences: false).map(String.init), selectedIndex: sel))
                s.environment = env
            }
        case "envdel":
            if let s = session { var env = s.environment; env.removeVariable(arg); s.environment = env }
        case "globalenv":
            // globalenv:Name:K=v,K2=v2  creates (or replaces vars of) a global env and makes the tab inherit it
            let parts = arg.split(separator: ":", maxSplits: 1).map(String.init)
            if parts.count == 2, let s = session {
                let vars = parts[1].split(separator: ",").compactMap { kv -> EnvVariable? in
                    let p = kv.split(separator: "=", maxSplits: 1).map(String.init)
                    return p.count == 2 ? EnvVariable(name: p[0], values: [p[1]]) : nil
                }
                let store = AppEnvironments.store
                if var existing = store.environments.first(where: { $0.name == parts[0] }) {
                    existing.variables = vars; store.update(existing)
                } else if let created = try? store.create(name: parts[0], variables: vars) {
                    var env = s.environment; env.inheritsFrom = created.id; s.environment = env
                }
            }
        case "focussearch":
            if let window = NSApp.keyWindow ?? session?.terminalView.window,
               let field = findField(in: window.contentView, placeholder: "Search variables") {
                window.makeFirstResponder(field)
            } else { print("[driver] search field not found") }
        case "focusname":
            if let window = NSApp.keyWindow, let s = session,
               let field = findField(in: window.contentView, placeholder: s.folderTitle) {
                window.makeFirstResponder(field)
                print("[driver] focused name field")
            } else { print("[driver] name field not found") }
        case "lastout":
            if let b = session?.blocks.last { print("[driver] lastout=\(b.lines.map { $0.map(\.text).joined() })") }
        case "tabimport":
            if let s = session, let text = try? String(contentsOfFile: arg, encoding: .utf8) {
                let r = DotEnvParser.parse(text)
                print("[driver] import: \(s.importDotEnv(r.pairs)) imported, \(r.skipped) skipped")
            }
        case "importfile":
            importPaths.append(arg)
        case "exportfile":
            exportPaths.append(arg)
        case "historysearch":
            session?.openHistorySearch()
            delay = 0.8
        case "importenv":
            // Same as Import .env… in the tab's Environment panel (the file comes from importfile:).
            NotificationCenter.default.post(name: Notification.Name("aeot.debug.importEnv"), object: nil)
            delay = 0.6
        case "exportenv":
            // Same as Export .env… in the tab's Environment panel.
            NotificationCenter.default.post(name: Notification.Name("aeot.debug.exportEnv"), object: nil)
            delay = 0.5
        case "runalias":
            if let s = session, let v = s.aliases.resolved(global: s.inheritedAliases).first(where: { $0.variable.name == arg }) {
                s.runAlias(v.variable.name, command: v.variable.value ?? "")
            }
            delay = 0.8
        case "inputbox":
            print("[driver] input=\(session?.inputTextView.string.debugDescription ?? "-")")
        case "run":
            session?.runCommand(arg)
            delay = 0.8
        case "cdsub":
            // Same as picking a subfolder in the folder chip.
            if let s = session, let parent = s.subfoldersParent, let name = s.subfolders.first(where: { $0.hasPrefix(arg) }) {
                s.runCommand("cd \(ShellQuote.quote((parent as NSString).appendingPathComponent(name)))")
            }
        case "chips":
            if let s = session {
                print("[driver] chips nodeProject=\(s.isNodeProject) dir=\(s.displayPath) sub=\(s.subfolders.prefix(5)) branch=\(s.branch ?? "-") branches=\(s.branches) node=\(s.nodeVersion ?? "-") installed=\(s.installedNodeVersions.prefix(4))")
            }
        case "saveas":
            if let st = store { _ = AppWorkspaces.saveAs(st, name: arg) }
        case "answer":
            promptAnswers.append(arg)
        case "ws":
            let names = AppWorkspaces.store.workspaces.map { "\($0.name)[\($0.tabs.map(\.directory).joined(separator: ","))|sel=\($0.selectedIndex.map(String.init) ?? "-")]" }
            print("[driver] workspaces=\(names) windows=\(TabStore.allStores.map { "\($0.workspaceName ?? "-"):\($0.orderedSessions.map(\.displayPath))" })")
        case "aiclaudestatus":
            AppAI.detectClaudeCode()
            if let path = AppAI.store.connections.first(where: { $0.kind == .claudeCode })?.executablePath {
                Task { let st = await AppAI.claudeStatus(path: path); print("[driver] claude path=\(path) version=\(st.version ?? "-") loggedIn=\(String(describing: st.loggedIn))") }
            } else { print("[driver] claude not found") }
            delay = 6
        case "aiask":
            session?.chat.ask(arg)
        case "aiaskblock":
            if let s = session, let b = s.blocks.last(where: { $0.command != nil }) { s.askAI(about: b) }
        case "aistop":
            session?.chat.stop()
        case "aistate":
            if let c = session?.chat {
                for e in c.entries { print("[driver] ai \(e.role == .user ? "user" : "ai") state=\(e.state) att=\(e.attachments) text=\(e.text.debugDescription)") }
            }
        case "aifakeanswer":
            // Shows a canned Markdown answer in the chat (rendering check, no AI call).
            session?.chat.debugAppend(question: "md?", answer: arg.replacingOccurrences(of: "\\n", with: "\n"))
        case "askpopover":
            // Opens the Ask AI question box of the last block (as if its button was clicked).
            if let b = session?.blocks.last(where: { $0.command != nil }) {
                NotificationCenter.default.post(name: Notification.Name("aeot.debug.askBlock"), object: b.id)
            }
            delay = 0.8
        case "poptype":
            // Types into the focused field of the open popover and presses Return.
            if let pop = NSApp.windows.first(where: { $0.isVisible && (String(describing: type(of: $0)).contains("Popover") || $0 is DropdownPanel) }),
               let field = pop.firstResponder as? NSTextView {
                field.insertText(arg, replacementRange: field.selectedRange())
                field.doCommand(by: #selector(NSResponder.insertNewline(_:)))
            } else { print("[driver] no popover field") }
            delay = 0.5
        case "settingsopenfirst":
            NotificationCenter.default.post(name: Notification.Name("aeot.debug.settingsOpenFirst"), object: nil)
            delay = 0.6
        case "typesearch":
            // Types into the sidebar's "Search tabs" field.
            if let window = session?.terminalView.window, let field = findField(in: window.contentView, placeholder: "Search tabs") {
                window.makeFirstResponder(field)
                (field.currentEditor() as? NSTextView)?.insertText(arg, replacementRange: NSRange(location: 0, length: 0))
            } else { print("[driver] search field not found") }
            delay = 0.5
        case "resetlook":
            // Forgets the background / blur-style choices (back to the defaults).
            for key in ["backgroundStyle", "blurStyle", "customBackgroundColor"] { UserDefaults.standard.removeObject(forKey: key) }
        case "winbuttons":
            if let w = session?.terminalView.window {
                print("[driver] fullScreen=\(w.styleMask.contains(.fullScreen)) systemCloseHidden=\(w.standardWindowButton(.closeButton)?.isHidden ?? true)")
            }
        case "tablecheck":
            // Lists the tables in the window and whether they refuse keyboard focus.
            func tables(_ v: NSView) -> [NSTableView] { (v as? NSTableView).map { [$0] } ?? [] + v.subviews.flatMap(tables) }
            if let root = session?.terminalView.window?.contentView {
                print("[driver] tables=\(tables(root).map { "rows=\($0.numberOfRows) refuses=\($0.refusesFirstResponder)" })")
            }
        case "find":
            // Opens find-in-output with a query (the bar updates its matches).
            session?.search.open()
            session?.search.query = arg
            delay = 0.6
        case "findnext":
            session?.search.next()
        case "findstate":
            if let f = session?.search {
                print("[driver] find visible=\(f.isVisible) hits=\(f.hits.count) current=\(f.current) error=\(f.error ?? "-")")
            }
        case "hovertab":
            // Shows the hover background of tab N (0-based) without a mouse.
            NotificationCenter.default.post(name: Notification.Name("aeot.debug.hoverTab"), object: Int(arg) ?? 0)
            delay = 0.4
        case "unselect":
            session?.clearSelections()
        case "chipstate":
            if let s = session {
                print("[driver] selected=\(s.selectedBlockIDs) text=\(s.textSelection.map { "\($0.blockID):\($0.text.debugDescription)" } ?? "-") sharing=\(s.chat.sharesOutput)")
            }
        case "selectlast":
            // selectlast        picks the newest command block; selectlast:add adds it (⌘-click).
            if let s = session, let b = s.blocks.last(where: { $0.command != nil }) { s.select(block: b.id, extend: arg == "add") }
            delay = 0.5
        case "selectblock":
            // selectblock:<n>[:add]  picks the n-th command block (0-based).
            let parts = arg.split(separator: ":")
            if let s = session, let n = parts.first.flatMap({ Int($0) }) {
                let commands = s.blocks.filter { $0.command != nil }
                if commands.indices.contains(n) { s.select(block: commands[n].id, extend: parts.count > 1) }
            }
            delay = 0.5
        case "aipermit":
            // aipermit:once|tab|deny  answers the share card.
            session?.chat.resolvePermission(arg == "tab" ? .tab : arg == "deny" ? .deny : .once)
        case "aiaskctx":
            // Asks like the composer does: with the picked blocks and selected text.
            if let s = session {
                let ids = Set(s.selectedBlockIDs)
                s.chat.ask(arg, context: ChatModel.Context(blocks: s.blocks.filter { ids.contains($0.id) }, selection: s.textSelection))
            }
        case "winsize":
            // winsize:<width>x<height> in points (for screenshots).
            let parts = arg.split(separator: "x").compactMap { Double($0) }
            if parts.count == 2, let window = session?.terminalView.window {
                var f = window.frame
                f.origin.y += f.size.height - parts[1]
                f.size = NSSize(width: parts[0], height: parts[1])
                window.setFrame(f, display: true)
            }
            delay = 0.5
        case "winwidth":
            // winwidth:<points> resizes the window, as dragging its edge would.
            if let window = session?.terminalView.window, let w = Double(arg) {
                var f = window.frame
                f.size.width = CGFloat(w)
                window.setFrame(f, display: true)
            }
            delay = 1
        case "screensnap":
            // The window as composited on screen (not redrawn into a bitmap like `snap`).
            if let window = session?.terminalView.window,
               let image = CGWindowListCreateImage(.null, .optionIncludingWindow, CGWindowID(window.windowNumber), [.boundsIgnoreFraming, .bestResolution]) {
                try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: arg))
                print("[driver] screensnap \(arg)")
            }
        case "drawcheck":
            // Each block text view on screen: how much of its visible part AppKit actually drew
            // since its text last changed (a snapshot forces a redraw, so it can't show this).
            if let window = session?.terminalView.window {
                for case let tv as BlockTextView in allBlockTexts(in: window.contentView) {
                    let visible = tv.visibleRect
                    guard visible.height > 0 else { continue }
                    let drawn = visible.intersection(tv.debugDrawn)
                    print("[driver] drawcheck layer=\(tv.layer.map { "\(type(of: $0)) \(Int($0.bounds.height)) scale=\($0.contentsScale)" } ?? "none") window-scale=\(window.backingScaleFactor)")
                    print("[driver] drawcheck frame=\(Int(tv.frame.height)) visible=\(Int(visible.minY))..\(Int(visible.maxY)) drawn=\(Int(tv.debugDrawn.minY))..\(Int(tv.debugDrawn.maxY)) covered=\(Int(drawn.height))/\(Int(visible.height))")
                }
            }
        case "scrollstate":
            // The block list: content height, visible area, and how far past the end it is scrolled.
            if let window = session?.terminalView.window,
               let scroll = allBlockTexts(in: window.contentView).last?.enclosingScrollView, let doc = scroll.documentView {
                let clip = scroll.contentView.bounds
                let below = doc.isFlipped ? clip.maxY - doc.frame.height : -clip.minY
                print("[driver] scrollstate doc=\(Int(doc.frame.height)) visibleY=\(Int(clip.minY))..\(Int(clip.maxY)) pastEnd=\(Int(below)) cols=\(session?.terminalView.columns ?? 0)")
            }
        case "taborder":
            UserDefaults.standard.set(arg, forKey: "inspectorTabOrder")
        case "sidebar":
            UserDefaults.standard.set(arg != "off", forKey: "sidebarVisible")
        case "closetab":
            store?.requestCloseSelected()
        case "aigen":
            session?.sourceControl.generateCommitMessage()
        case "aigenstate":
            if let m = session?.sourceControl {
                print("[driver] aigen busy=\(m.isGenerating) error=\(m.generateError ?? "-") message=\(m.commitMessage.debugDescription)")
            }
        case "aimodel":
            // aimodel:chat=haiku / aimodel:commitMessage=haiku (keeps the connection)
            let kv = arg.split(separator: "=", maxSplits: 1).map(String.init)
            if kv.count == 2, let f = AIFeature(rawValue: kv[0]) {
                AppAI.store.setChoice(f, AIFeatureChoice(connectionID: AppAI.store.choice(f).connectionID, model: kv[1]))
            }
        case "aiadd":
            // An OpenAI-compatible connection named arg, pointed at local Ollama.
            _ = try? AppAI.store.add(kind: .openAICompatible, name: arg, baseURL: "http://localhost:11434/v1")
        case "aiping":
            // A real one-shot request through the built-in Claude Code connection (model = arg).
            AppAI.detectClaudeCode()
            if let c = AppAI.store.connections.first(where: { $0.kind == .claudeCode }) {
                let req = AIRequest(system: "You are a test.", messages: [AIMessage(role: .user, text: "Reply with exactly: pong")])
                Task {
                    var text = ""
                    do { for try await t in AppAI.stream(req, connection: c, model: arg) { text += t } ; print("[driver] aiping ok=\(text.debugDescription)") }
                    catch { print("[driver] aiping error=\(error.localizedDescription)") }
                }
            }
            delay = 25
        case "wsconfirm":
            // Answers the inline "replace tabs?" banner: replace / new / cancel.
            if let st = store, let pending = st.pendingReplace {
                st.pendingReplace = nil
                switch (arg, pending) {
                case ("replace", .workspace(let ws)): st.load(ws)
                case ("replace", .fresh): st.startFresh()
                case ("new", .workspace(let ws)): if let open = openWindowAction { AppWorkspaces.openInNewWindow(ws, openWindow: open) }
                case ("new", .fresh): openWindowAction?(id: AEOTApp.mainWindowID)
                default: break
                }
            }
            delay = 1.5
        case "wsnew":
            if let open = openWindowAction { AppWorkspaces.newWorkspace(openWindow: open) }
            delay = 1.5
        case "wsstate":
            if let st = store {
                print("[driver] wsstate name=\(st.workspaceName ?? "nil") tabs=\(st.orderedSessions.count) pending=\(st.pendingReplace?.key ?? "nil")")
            }
        case "wsopen":
            if let ws = AppWorkspaces.store.workspaces.first(where: { $0.name == arg }), let open = openWindowAction {
                AppWorkspaces.open(ws, openWindow: open)
            }
            delay = 1.5
        case "prefs":
            let st = AppSettings.shared
            print("[driver] prefs theme=\(st.theme) transparency=\(st.transparency) blur=\(st.blurEnabled)")
        case "focus":
            print("[driver] active=\(NSApp.isActive) key=\(NSApp.keyWindow != nil)")
        case "activate":
            NSApp.activate(ignoringOtherApps: true)
            NSApp.windows.first(where: \.isVisible)?.makeKeyAndOrderFront(nil)
            delay = 0.5
        case "wait": delay = Double(arg) ?? 1
        case "log":
            if let s = session {
                print("[driver] mode=\(s.mode) atPrompt=\(s.atPrompt) title=\(s.title) path=\(s.displayPath) box=\(s.inputTextView.string.debugDescription) blocks=\(s.blocks.map { "\($0.command ?? "<startup>")|\($0.isRunning ? "run" : ($0.isFailed ? "fail" : "ok"))|\($0.lines.count)" }) firstResponder=\(type(of: s.terminalView.window?.firstResponder))")
            }
        case "snap": snapshot(to: arg)
        case "quit":
            restorePreferences()
            NSApp.terminate(nil)
        default: print("[driver] unknown: \(line)")
        }
        fflush(stdout)
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { run(rest) }
    }

    /// Sends a synthesized key event through NSApp so menus and views see it as a real press.
    private static func sendKeyEvent(_ chars: String, flags: NSEvent.ModifierFlags, keyCode: UInt16) {
        guard let window = NSApp.keyWindow ?? NSApp.windows.first(where: \.isVisible),
              let ev = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0,
                                        windowNumber: window.windowNumber, context: nil, characters: chars,
                                        charactersIgnoringModifiers: chars, isARepeat: false, keyCode: keyCode) else { return }
        NSApp.sendEvent(ev)
    }

    private static func findField(in view: NSView?, placeholder: String) -> NSTextField? {
        guard let view else { return nil }
        if let f = view as? NSTextField, f.isEditable, f.placeholderString == placeholder { return f }
        for sub in view.subviews { if let found = findField(in: sub, placeholder: placeholder) { return found } }
        return nil
    }

    private static func findAnyField(in view: NSView?) -> NSTextField? {
        guard let view else { return nil }
        if let f = view as? NSTextField, f.isEditable { return f }
        for sub in view.subviews { if let found = findAnyField(in: sub) { return found } }
        return nil
    }

    private static func findBlockText(in view: NSView?) -> NSView? {
        guard let view else { return nil }
        if view is BlockTextView { return view }
        for sub in view.subviews { if let found = findBlockText(in: sub) { return found } }
        return nil
    }

    private static func allBlockTexts(in view: NSView?) -> [NSView] {
        guard let view else { return [] }
        if view is BlockTextView { return [view] }
        return view.subviews.flatMap { allBlockTexts(in: $0) }
    }

    /// Panel preferences a script may change. Debug and release share UserDefaults, so
    /// they are put back as they were before quitting.
    private static let preservedKeys = [RightPanelMode.storageKey, AppPanel.settingsWidthKey,
                                        SettingsPage.storageKey, "inspectorTab"]
    private static var preserved: [String: Any] = [:]

    private static func savePreferences() {
        for key in preservedKeys {
            if let value = UserDefaults.standard.object(forKey: key) { preserved[key] = value }
        }
    }

    private static func restorePreferences() {
        for key in preservedKeys {
            if let value = preserved[key] {
                UserDefaults.standard.set(value, forKey: key)
            } else {
                UserDefaults.standard.removeObject(forKey: key)
            }
        }
    }

    private static func split(_ line: String) -> (String, String) {
        guard let i = line.firstIndex(of: ":") else { return (line, "") }
        return (String(line[..<i]), String(line[line.index(after: i)...]))
    }

    private static func snapshot(to path: String) {
        let withBackdrop = path.contains("backdrop")
        if path.contains("popover"),
           let pop = NSApp.windows.first(where: { $0.isVisible && (String(describing: type(of: $0)).contains("Popover") || $0 is DropdownPanel) }),
           let image = CGWindowListCreateImage(.null, .optionIncludingWindow, CGWindowID(pop.windowNumber), [.boundsIgnoreFraming, .bestResolution]) {
            try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
            print("[driver] snap \(path)")
            return
        }
        let candidate = NSApp.keyWindow ?? NSApp.windows.first(where: { $0.isVisible && $0.contentView != nil })
        guard let window = candidate,
              let image = CGWindowListCreateImage(withBackdrop ? window.frame.flippedForCG : .null,
                                                  withBackdrop ? [.optionOnScreenBelowWindow, .optionIncludingWindow] : .optionIncludingWindow,
                                                  CGWindowID(window.windowNumber),
                                                  [.boundsIgnoreFraming, .bestResolution]) else {
            print("[driver] snap failed"); return
        }
        let rep = NSBitmapImageRep(cgImage: image)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
        print("[driver] snap \(path)")
    }
}

private extension NSRect {
    /// Converts an AppKit screen rect (origin bottom-left) to CG global coordinates (origin top-left).
    var flippedForCG: CGRect {
        let screenHeight = NSScreen.screens.first?.frame.height ?? 0
        return CGRect(x: minX, y: screenHeight - maxY, width: width, height: height)
    }
}
#endif
