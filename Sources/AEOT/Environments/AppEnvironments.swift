import AppKit
import AEOTCore

/// App-wide global environments and per-tab environment files.
@MainActor
enum AppEnvironments {
    static let store = EnvironmentStore(fileURL: supportDirectory.appendingPathComponent("environments.json"))

    /// `~/Library/Application Support`.
    static var applicationSupport: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
    }

    /// AEOT's own folder in Application Support (never overridden).
    static var standardSupportDirectory: URL {
        applicationSupport.appendingPathComponent("AEOT", isDirectory: true)
    }

    /// Where AEOT keeps its data: environments, aliases, history, saved tab output.
    static var supportDirectory: URL {
        #if DEBUG
        if let override = ProcessInfo.processInfo.environment["AEOT_SUPPORT_DIR"] {
            return URL(fileURLWithPath: override)
        }
        #endif
        return standardSupportDirectory
    }

    /// Removes per-tab env files left behind by a crash or force-quit (one app instance,
    /// so none of them belongs to a live tab at launch).
    static func removeStaleSessionFiles() {
        try? FileManager.default.removeItem(at: supportDirectory.appendingPathComponent("sessions"))
    }

    /// Where a tab's generated env script lives.
    static func sessionFile(for id: UUID) -> URL {
        supportDirectory.appendingPathComponent("sessions/\(id.uuidString).zsh")
    }
}
