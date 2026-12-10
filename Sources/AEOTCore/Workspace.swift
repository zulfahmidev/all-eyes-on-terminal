import Foundation
import Observation

/// One saved tab. More per-tab settings (env, startup command…) can be added as
/// optional fields without breaking existing files.
public struct WorkspaceTab: Codable, Equatable {
    public var directory: String
    /// The tab's custom name (nil: named after its folder).
    public var name: String?
    /// The tab's environment (nil: none, as in files written before environments existed).
    public var environment: TabEnvironment?
    /// The tab's aliases (nil: none).
    public var aliases: TabEnvironment?
    /// The tab's notes (nil: none, as in files written before notes existed).
    public var note: String?
    /// Where the tab's saved output lives (`tablogs/<logID>/`); nil: none yet.
    public var logID: UUID?
    /// The sidebar group the tab is in (one of the window's `groups`); nil: none.
    public var group: UUID?

    public init(directory: String, name: String? = nil, environment: TabEnvironment? = nil, aliases: TabEnvironment? = nil,
                note: String? = nil, logID: UUID? = nil, group: UUID? = nil) {
        self.directory = directory
        self.name = name
        self.environment = environment
        self.aliases = aliases
        self.note = note
        self.logID = logID
        self.group = group
    }

    /// The saved folder, or `home` if it no longer exists.
    public func resolvedDirectory(home: String, fileExists: (String) -> Bool) -> String {
        fileExists(directory) ? directory : home
    }
}

/// A named, saved set of tabs.
public struct Workspace: Codable, Identifiable, Equatable {
    public var id: UUID
    public var name: String
    public var tabs: [WorkspaceTab]
    /// The sidebar's tab groups (nil: none, as in files written before groups existed).
    public var groups: [TabGroup]?
    public var selectedIndex: Int?
    public var createdAt: Date
    public var updatedAt: Date
}

public enum WorkspaceError: Error, Equatable {
    case blankName, nameTaken
}

/// Saved workspaces, persisted as JSON (`{"version":1,"workspaces":[…]}`).
@Observable
public final class WorkspaceStore {
    public private(set) var workspaces: [Workspace] = []

    @ObservationIgnored private let fileURL: URL
    @ObservationIgnored private let now: () -> Date
    /// The file existed but couldn't be read; it is backed up before the first save.
    @ObservationIgnored private var unreadableFile = false

    private struct FileContents: Codable {
        var version: Int
        var workspaces: [Workspace]
    }

    public init(fileURL: URL, now: @escaping () -> Date = Date.init) {
        self.fileURL = fileURL
        self.now = now
        load()
    }

    public func workspace(_ id: UUID) -> Workspace? {
        workspaces.first { $0.id == id }
    }

    @discardableResult
    public func create(name: String, tabs: [WorkspaceTab], groups: [TabGroup]? = nil, selectedIndex: Int?) throws -> Workspace {
        let clean = try validated(name, excluding: nil)
        let date = now()
        let ws = Workspace(id: UUID(), name: clean, tabs: tabs, groups: groups.flatMap { $0.isEmpty ? nil : $0 },
                           selectedIndex: selectedIndex, createdAt: date, updatedAt: date)
        workspaces.append(ws)
        commit()
        return ws
    }

    public func update(_ id: UUID, tabs: [WorkspaceTab], groups: [TabGroup]? = nil, selectedIndex: Int?) {
        guard let i = index(id) else { return }
        let groups = groups.flatMap { $0.isEmpty ? nil : $0 }
        // Log ids are bookkeeping and collapsing a group is just a view: neither is an edit.
        let unlogged = { (t: [WorkspaceTab]) in t.map { var x = $0; x.logID = nil; return x } }
        let shape = { (g: [TabGroup]?) in g?.map { TabGroup(id: $0.id, name: $0.name) } }
        let edited = unlogged(workspaces[i].tabs) != unlogged(tabs) || workspaces[i].selectedIndex != selectedIndex
            || shape(workspaces[i].groups) != shape(groups)
        workspaces[i].tabs = tabs
        workspaces[i].groups = groups
        workspaces[i].selectedIndex = selectedIndex
        if edited { workspaces[i].updatedAt = now() }
        commit()
    }

    public func rename(_ id: UUID, to name: String) throws {
        guard let i = index(id) else { return }
        workspaces[i].name = try validated(name, excluding: id)
        workspaces[i].updatedAt = now()
        commit()
    }

    /// Copies a workspace as "<name> copy", "<name> copy 2", … The copy starts without
    /// saved output: its tabs get log ids of their own when they are opened.
    @discardableResult
    public func duplicate(_ id: UUID) -> Workspace? {
        guard let original = workspace(id) else { return nil }
        let base = "\(original.name) copy"
        var name = base
        var n = 2
        while isTaken(name, excluding: nil) {
            name = "\(base) \(n)"
            n += 1
        }
        let date = now()
        let tabs = original.tabs.map { tab in
            var t = tab
            t.logID = nil
            return t
        }
        let copy = Workspace(id: UUID(), name: name, tabs: tabs, groups: original.groups, selectedIndex: original.selectedIndex,
                             createdAt: date, updatedAt: date)
        workspaces.append(copy)
        commit()
        return copy
    }

    public func delete(_ id: UUID) {
        workspaces.removeAll { $0.id == id }
        commit()
    }

    // MARK: - Private

    private func index(_ id: UUID) -> Int? { workspaces.firstIndex { $0.id == id } }

    private func validated(_ name: String, excluding id: UUID?) throws -> String {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { throw WorkspaceError.blankName }
        guard !isTaken(clean, excluding: id) else { throw WorkspaceError.nameTaken }
        return clean
    }

    private func isTaken(_ name: String, excluding id: UUID?) -> Bool {
        workspaces.contains { $0.id != id && $0.name.caseInsensitiveCompare(name) == .orderedSame }
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL) else { return }
        do {
            workspaces = try JSONDecoder().decode(FileContents.self, from: data).workspaces
            sort()
        } catch {
            unreadableFile = true
        }
    }

    private func sort() {
        workspaces.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private func commit() {
        sort()
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            if unreadableFile {
                let backup = fileURL.appendingPathExtension("unreadable")
                try? fm.removeItem(at: backup)
                try? fm.copyItem(at: fileURL, to: backup)
                unreadableFile = false
            }
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(FileContents(version: 1, workspaces: workspaces))
            // Tabs may carry environment values, so keep the file private.
            try PrivateFile.write(data, to: fileURL)
        } catch {
            // Keep the in-memory state; the next change retries the write.
        }
    }
}

/// Whether opening a workspace may reuse (replace the tabs of) an existing window.
public enum WorkspaceOpenPolicy {
    /// Only a window with a single tab that never ran a command, has nothing running and
    /// isn't already a workspace — so no shell state or work can be lost.
    public static func canReplace(tabCount: Int, hasWorkspace: Bool, didRunCommand: Bool, hasRunningProcess: Bool) -> Bool {
        tabCount == 1 && !hasWorkspace && !didRunCommand && !hasRunningProcess
    }

    /// What replacing a window's tabs with a workspace will close, for the warning.
    public static func replaceDetail(tabCount: Int, runningCount: Int) -> String {
        var text = tabCount == 1 ? "The tab in this window will be closed." : "The \(tabCount) tabs in this window will be closed."
        if runningCount == 1 {
            text += tabCount == 1 ? " Its running command will be stopped." : " 1 is running a command, which will be stopped."
        } else if runningCount > 1 {
            text += " \(runningCount) are running commands, which will be stopped."
        }
        return text
    }

    /// What happens to the closing tabs' work, for the warning: a workspace with autosave
    /// keeps everything; without autosave, unsaved changes go; unnamed tabs aren't kept.
    public static func saveNote(workspaceName: String?, autosave: Bool) -> String {
        guard let name = workspaceName else { return "To keep them, save them as a workspace first (\u{21E7}\u{2318}S)." }
        return autosave ? "\u{201C}\(name)\u{201D} is saved automatically, output included."
                        : "Changes to \u{201C}\(name)\u{201D} since its last save are lost (\u{2318}S saves)."
    }
}
