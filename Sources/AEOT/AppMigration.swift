import Foundation
import AEOTCore

/// First launch after the rename from "jterm": moves the old data folder and copies the old
/// preferences. Keychain items move later, when a key is first read (`AIKeychain`).
@MainActor
enum AppMigration {
    static func run() {
        #if DEBUG
        // Test runs keep their data in a scratch folder: never move the real data there.
        // AEOT_LEGACY_SUPPORT_DIR names a fake old folder to migrate instead.
        let environment = ProcessInfo.processInfo.environment
        if environment["AEOT_SUPPORT_DIR"] != nil {
            if let legacy = environment["AEOT_LEGACY_SUPPORT_DIR"] {
                let outcome = LegacyMigration.moveSupportFolder(from: URL(fileURLWithPath: legacy),
                                                                to: AppEnvironments.supportDirectory)
                print("[driver] migration folder=\(outcome)")
            }
            return
        }
        #endif
        LegacyMigration.moveSupportFolder(
            from: AppEnvironments.applicationSupport.appendingPathComponent(LegacyMigration.legacyFolderName, isDirectory: true),
            to: AppEnvironments.standardSupportDirectory)
        LegacyMigration.copyPreferences(UserDefaults.standard.persistentDomain(forName: LegacyMigration.legacyBundleID),
                                        into: .standard)
    }
}
