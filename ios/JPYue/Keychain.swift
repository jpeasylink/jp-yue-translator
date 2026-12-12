import Foundation
import Security

/// The API key lives in the iPhone's Keychain: safer than plain settings, and it survives reinstalling the app.
enum Keychain {
    private static let service = "com.jpeasylink.jpyuetranslator"

    static func get(_ account: String) -> String? {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecAttrAccount as String: account, kSecReturnData as String: true,
                                kSecMatchLimit as String: kSecMatchLimitOne]
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }

    static func set(_ account: String, _ value: String) {
        let base: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                   kSecAttrAccount as String: account]
        SecItemDelete(base as CFDictionary)
        guard !value.isEmpty else { return }
        var add = base
        add[kSecValueData as String] = Data(value.utf8)
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(add as CFDictionary, nil)
    }
}

enum APIKey {
    static var value: String {
        get {
            if let k = Keychain.get("anthropic"), !k.isEmpty { return k }
            // move a key saved by the first version out of plain settings
            let old = UserDefaults.standard.str(K.key, "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !old.isEmpty { Keychain.set("anthropic", old); UserDefaults.standard.removeObject(forKey: K.key) }
            return old
        }
        set { Keychain.set("anthropic", newValue.trimmingCharacters(in: .whitespacesAndNewlines)) }
    }
}
