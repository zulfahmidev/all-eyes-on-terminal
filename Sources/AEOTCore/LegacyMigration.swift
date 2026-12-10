import Foundation

/// Carries data over from the app's earlier name ("jterm", 0.4.x and before): its data
/// folder, its preferences and (lazily, see the app's `AIKeychain`) its Keychain items.
public enum LegacyMigration {
    /// Bundle identifier, data folder name and Keychain service used before the rename.
    public static let legacyBundleID = "com.jubelio.jterm"
    public static let legacyFolderName = "jterm"
    public static let legacyKeychainService = "com.jubelio.jterm.ai"
    /// Set once the old preferences were looked at, so they are copied at most once.
    public static let preferencesMarker = "migratedLegacyPreferences"

    public enum FolderOutcome: Equatable, Sendable {
        /// The old folder now lives at the new path.
        case moved
        /// No old folder.
        case nothingToMove
        /// The new folder already exists: it is never replaced, the old one is left alone.
        case keptExisting
        /// Something other than a real folder is at the old path (a link or a file): left alone.
        case skippedUnsafe
        /// The move failed; nothing changed.
        case failed
    }

    /// Moves the old data folder to `new` when only the old one exists. Symbolic links are
    /// not followed. The moved folder is made private (0700); its files keep their own
    /// permissions (AEOT wrote them 0600).
    @discardableResult
    public static func moveSupportFolder(from old: URL, to new: URL, fileManager: FileManager = .default) -> FolderOutcome {
        if (try? fileManager.attributesOfItem(atPath: new.path)) != nil { return .keptExisting }
        guard let attributes = try? fileManager.attributesOfItem(atPath: old.path) else { return .nothingToMove }
        guard attributes[.type] as? FileAttributeType == .typeDirectory else { return .skippedUnsafe }
        do {
            try fileManager.createDirectory(at: new.deletingLastPathComponent(), withIntermediateDirectories: true)
            try fileManager.moveItem(at: old, to: new)
            try fileManager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: new.path)
            return .moved
        } catch {
            return .failed
        }
    }

    /// Copies the old preferences into `defaults` once: keys that already have a value keep
    /// it. Returns how many keys were copied.
    @discardableResult
    public static func copyPreferences(_ legacy: [String: Any]?, into defaults: UserDefaults) -> Int {
        guard !defaults.bool(forKey: preferencesMarker) else { return 0 }
        var copied = 0
        for (key, value) in legacy ?? [:] where defaults.object(forKey: key) == nil {
            defaults.set(value, forKey: key)
            copied += 1
        }
        defaults.set(true, forKey: preferencesMarker)
        return copied
    }
}
