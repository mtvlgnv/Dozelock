import Foundation
import Security

/// All accounts live in one login-keychain item that only this signed app can read.
enum Vault {
    struct Failure: LocalizedError {
        var status: OSStatus
        var errorDescription: String? {
            let reason = SecCopyErrorMessageString(status, nil) as String? ?? "error \(status)"
            return "Keychain: \(reason)"
        }
    }

    /// The app was first called Latch. This and the bundle id keep that name so saved accounts stay readable.
    /// Tests use their own item.
    static var service = "com.matveiloginov.latch"

    private static var base: [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: "accounts"]
    }

    /// Returns [] only when nothing was ever saved. Any other problem throws,
    /// so a failed read can never be mistaken for an empty list and overwritten.
    static func load() throws -> [Account] {
        var query = base
        query[kSecReturnData] = true
        query[kSecMatchLimit] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecItemNotFound { return [] }
        guard status == errSecSuccess, let data = item as? Data else { throw Failure(status: status) }
        return try JSONDecoder().decode([Account].self, from: data)
    }

    static func save(_ accounts: [Account]) throws {
        let data = try JSONEncoder().encode(accounts)
        var status = SecItemUpdate(base as CFDictionary, [kSecValueData: data] as CFDictionary)
        if status == errSecItemNotFound {
            var item = base
            item[kSecValueData] = data
            item[kSecAttrLabel] = "Dozelock accounts"
            status = SecItemAdd(item as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw Failure(status: status) }
    }
}
