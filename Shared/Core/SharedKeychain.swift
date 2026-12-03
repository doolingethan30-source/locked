import Foundation
import Security

/// Keychain items shared with extensions via a keychain access group.
enum SharedKeychain {
    enum Account: String {
        case deviceKey = "locked.deviceKey"
    }

    private static func baseQuery(_ account: Account) -> [String: Any] {
        var q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "com.locked.shared",
            kSecAttrAccount as String: account.rawValue,
        ]
        if !AppConfig.keychainGroup.isEmpty {
            q[kSecAttrAccessGroup as String] = AppConfig.keychainGroup
        }
        return q
    }

    static func get(_ account: Account) -> String? {
        var q = baseQuery(account)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess,
              let data = out as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    @discardableResult
    static func set(_ value: String?, for account: Account) -> Bool {
        let q = baseQuery(account)
        guard let value, let data = value.data(using: .utf8) else {
            return SecItemDelete(q as CFDictionary) == errSecSuccess
        }
        let attrs: [String: Any] = [
            kSecValueData as String: data,
            // Extensions may run while the device is locked (after first unlock).
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        let status = SecItemUpdate(q as CFDictionary, attrs as CFDictionary)
        if status == errSecItemNotFound {
            var add = q
            attrs.forEach { add[$0.key] = $0.value }
            return SecItemAdd(add as CFDictionary, nil) == errSecSuccess
        }
        return status == errSecSuccess
    }
}
