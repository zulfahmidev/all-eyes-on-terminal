import Foundation

/// The windows and tabs open when AEOT last closed, to reopen them at launch.
public struct LastSession: Codable, Equatable, Sendable {
    public struct Window: Codable, Equatable, Sendable {
        /// The workspace the window showed, if any.
        public var workspaceID: UUID?
        public var tabs: [WorkspaceTab]
        /// The sidebar's tab groups (nil: none).
        public var groups: [TabGroup]?
        public var selectedIndex: Int?

        public init(workspaceID: UUID?, tabs: [WorkspaceTab], groups: [TabGroup]? = nil, selectedIndex: Int?) {
            self.workspaceID = workspaceID
            self.tabs = tabs
            self.groups = groups.flatMap { $0.isEmpty ? nil : $0 }
            self.selectedIndex = selectedIndex
        }
    }

    public var version = 1
    public var windows: [Window]

    public init(windows: [Window]) {
        self.windows = windows
    }
}

/// `lastsession.json` (private: tabs can carry environment values).
public struct LastSessionStore: Sendable {
    public let fileURL: URL
    public static let maxBytes = 1 << 20

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    /// nil when there is no file or it can't be used.
    public func load() -> LastSession? {
        guard let values = try? fileURL.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]),
              values.isRegularFile == true, values.isSymbolicLink != true,
              (values.fileSize ?? .max) <= Self.maxBytes,
              let data = try? Data(contentsOf: fileURL),
              let session = try? JSONDecoder().decode(LastSession.self, from: data), session.version == 1 else { return nil }
        return session
    }

    public func save(_ session: LastSession) throws {
        try PrivateFile.write(try JSONEncoder().encode(session), to: fileURL)
    }

    public func clear() {
        try? FileManager.default.removeItem(at: fileURL)
    }
}

/// Which saved tab logs are still wanted.
public enum TabLogReferences {
    public static func ids(workspaces: [Workspace], session: LastSession?) -> Set<UUID> {
        let tabs = workspaces.flatMap(\.tabs) + (session?.windows.flatMap(\.tabs) ?? [])
        return Set(tabs.compactMap(\.logID))
    }
}
