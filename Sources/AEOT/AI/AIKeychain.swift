import AEOTCore
import Foundation
import Security

/// API keys for AI connections, in the login Keychain (never in ai.json). Keys saved under
/// the app's earlier name move to the current service the first time they are read.
enum AIKeychain {
    /// The app's bundle identifier + ".ai", so a fork with its own identifier keeps its own keys.
    private static let service = (Bundle.main.bundleIdentifier ?? "aeot") + ".ai"

    private static func query(_ id: UUID, service: String = service) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: id.uuidString]
    }

    static func key(for id: UUID) -> String? {
        if let key = read(query(id)) { return key }
        // Saved before the rename: move it over (macOS may ask once to allow reading it).
        guard let legacy = read(query(id, service: LegacyMigration.legacyKeychainService)) else { return nil }
        if add(legacy, for: id) {
            SecItemDelete(query(id, service: LegacyMigration.legacyKeychainService) as CFDictionary)
        }
        return legacy
    }

    private static func read(_ base: [String: Any]) -> String? {
        var q = base
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private static func add(_ key: String, for id: UUID) -> Bool {
        var q = query(id)
        q[kSecValueData as String] = Data(key.utf8)
        q[kSecAttrLabel as String] = "AEOT AI connection"
        q[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlocked
        return SecItemAdd(q as CFDictionary, nil) == errSecSuccess
    }

    private static func exists(_ base: [String: Any]) -> Bool {
        var q = base
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        return SecItemCopyMatching(q as CFDictionary, nil) == errSecSuccess
    }

    /// Whether a key is saved. Asked on every render of the AI page, so it doesn't read the
    /// key itself and is cached until `setKey` changes it.
    @MainActor static func hasKey(for id: UUID) -> Bool {
        if let known = hasKeyCache[id] { return known }
        let found = exists(query(id)) || exists(query(id, service: LegacyMigration.legacyKeychainService))
        hasKeyCache[id] = found
        return found
    }

    @MainActor private static var hasKeyCache: [UUID: Bool] = [:]

    /// Saves (or, with nil/empty, deletes) the key. False when the Keychain refused.
    @discardableResult
    @MainActor static func setKey(_ key: String?, for id: UUID) -> Bool {
        hasKeyCache[id] = nil
        // A key saved under the earlier name goes too: deleting must really delete.
        SecItemDelete(query(id, service: LegacyMigration.legacyKeychainService) as CFDictionary)
        let deleted = SecItemDelete(query(id) as CFDictionary)
        guard let key, !key.isEmpty else { return deleted == errSecSuccess || deleted == errSecItemNotFound }
        return add(key, for: id)
    }
}
