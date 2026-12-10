import Foundation
import Security

/// The saved sign-in. It lives in the Parsonage app group's keychain so the
/// Today widget can read it too. A sign-in saved by an older build (in the
/// app's own keychain) is still found, and moved into the group on the next
/// launch.
enum SessionKeychain {
    private static let item: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "com.haydenindustries.parsonage",
        kSecAttrAccount as String: "api-session"
    ]

    /// Finds the sign-in wherever it was saved.
    static func load() throws -> String? {
        try read(item)
    }

    /// Only the copy the widget can see.
    static func loadShared() throws -> String? {
        var query = item
        query[kSecAttrAccessGroup as String] = SharedStore.appGroup
        return try read(query)
    }

    /// Saves into the app group, readable after the phone's first unlock so
    /// the widget can refresh while the phone is locked. If the app group
    /// isn't set up in signing yet, it falls back to the app's own keychain so
    /// sign-in still works (the widget then shows "Open Parsonage").
    static func save(_ token: String) throws {
        try clear()
        let data = Data(token.utf8)
        var shared = item
        shared[kSecValueData as String] = data
        shared[kSecAttrAccessGroup as String] = SharedStore.appGroup
        shared[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        if SecItemAdd(shared as CFDictionary, nil) == errSecSuccess { return }

        var local = item
        local[kSecValueData as String] = data
        local[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        guard SecItemAdd(local as CFDictionary, nil) == errSecSuccess else { throw KeychainFailure() }
    }

    /// Removes every copy, in the app group and in the app's own keychain.
    static func clear() throws {
        let status = SecItemDelete(item as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw KeychainFailure() }
    }

    private static func read(_ base: [String: Any]) throws -> String? {
        var query = base
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess,
              let data = result as? Data,
              let token = String(data: data, encoding: .utf8) else { throw KeychainFailure() }
        return token
    }

    private struct KeychainFailure: LocalizedError {
        var errorDescription: String? { "Parsonage couldn’t access the saved sign-in on this device." }
    }
}
