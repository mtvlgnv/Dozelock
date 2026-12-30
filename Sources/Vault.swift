import Foundation
import Security

/// Everything the app keeps in the keychain.
struct Saved: Codable, Equatable {
    var accounts: [Account] = []
    /// Kept here and not in the preferences, where any app could switch it off.
    var isLocked = false

    init(accounts: [Account] = [], isLocked: Bool = false) {
        self.accounts = accounts
        self.isLocked = isLocked
    }

    init(_ data: Data) throws {
        // The first version stored nothing but the list.
        if let accounts = try? JSONDecoder().decode([Account].self, from: data) {
            self.init(accounts: accounts)
        } else {
            self = try JSONDecoder().decode(Saved.self, from: data)
        }
    }
}

/// One keychain item that can hold the accounts.
protocol Place {
    /// nil only when nothing is stored there, or what was there has been erased. Without `asking`, a place macOS won't open
    /// without the user's password throws `Vault.Failure.needsPermission` instead of asking for it.
    func read(asking: Bool) throws -> Data?
    func write(_ data: Data) throws
    func erase()
}

enum Vault {
    enum Failure: LocalizedError, Equatable {
        case keychain(OSStatus), needsPermission, badCopy
        var errorDescription: String? {
            switch self {
            case .keychain(let status):
                "Keychain: \(SecCopyErrorMessageString(status, nil) as String? ?? "error \(status)")"
            case .needsPermission: "macOS needs your permission first."
            case .badCopy: "The new copy didn’t match, so nothing was changed."
            }
        }
    }

    /// Where accounts live now.
    nonisolated(unsafe) static var home: Place = KeychainItem(service: "com.matveiloginov.dozelock", group: KeychainItem.ownGroup)
    /// Where they may still be from before, newest first. The app was first called Latch.
    nonisolated(unsafe) static var earlier: [Place] =
        (KeychainItem.ownGroup == nil ? [] : [KeychainItem(service: "com.matveiloginov.dozelock", group: nil)])
            + [KeychainItem(service: "com.matveiloginov.latch", group: nil)]

    /// Returns nothing saved only when nothing ever was. Any other problem throws,
    /// so a failed read can never be mistaken for an empty list and overwritten.
    static func load(asking: Bool = false) throws -> Saved {
        if let data = try home.read(asking: asking) {
            let saved = try Saved(data)
            // The accounts have been read from their new home after a restart, so older copies can go.
            if !saved.accounts.isEmpty { earlier.forEach { $0.erase() } }
            return saved
        }
        for place in earlier {
            guard let data = try place.read(asking: asking) else { continue }
            let saved = try Saved(data)
            try save(saved)
            guard try home.read(asking: false).map(Saved.init) == saved else {
                home.erase()
                throw Failure.badCopy
            }
            return saved
        }
        return Saved()
    }

    static func save(_ saved: Saved) throws {
        try home.write(JSONEncoder().encode(saved))
    }
}

struct KeychainItem: Place {
    var service: String
    /// An access group puts the item in the data protection keychain, which only apps signed by the same
    /// developer can reach. That takes a provisioning profile, so builds without one use the login keychain.
    var group: String?

    static let ownGroup: String? = SecTaskCreateFromSelf(nil).flatMap {
        SecTaskCopyValueForEntitlement($0, "keychain-access-groups" as CFString, nil) as? [String]
    }?.first

    private var query: [CFString: Any] {
        var query: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: "accounts"]
        if let group {
            query[kSecUseDataProtectionKeychain] = true
            query[kSecAttrAccessGroup] = group
        }
        return query
    }

    func read(asking: Bool) throws -> Data? {
        var query = query
        query[kSecReturnData] = true
        query[kSecMatchLimit] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = asking ? SecItemCopyMatching(query as CFDictionary, &item)
            : quietly { SecItemCopyMatching(query as CFDictionary, &item) }
        switch status {
        case errSecSuccess: return (item as? Data).flatMap { $0.isEmpty ? nil : $0 }
        case errSecItemNotFound: return nil
        case errSecInteractionNotAllowed, errSecAuthFailed, errSecInteractionRequired: throw Vault.Failure.needsPermission
        default: throw Vault.Failure.keychain(status)
        }
    }

    func write(_ data: Data) throws {
        var status = SecItemUpdate(query as CFDictionary, [kSecValueData: data] as CFDictionary)
        if status == errSecItemNotFound {
            var item = query
            item[kSecValueData] = data
            item[kSecAttrLabel] = "Dozelock accounts"
            if group != nil { item[kSecAttrAccessible] = kSecAttrAccessibleWhenUnlocked }
            status = SecItemAdd(item as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw Vault.Failure.keychain(status) }
    }

    /// The login keychain only lets the very build that made an item delete it. Then empty it at least.
    func erase() {
        let status = quietly { SecItemDelete(query as CFDictionary) }
        if status != errSecSuccess, status != errSecItemNotFound { try? write(Data()) }
    }

    /// Runs something without macOS asking the user anything.
    private func quietly(_ work: () -> OSStatus) -> OSStatus {
        let questions: KeychainQuestions = self
        questions.allow(false)
        defer { questions.allow(true) }
        return work()
    }
}

/// The only way to keep the login keychain from asking is an old call. Going through a protocol
/// keeps its deprecation warning out of every build.
private protocol KeychainQuestions { func allow(_ on: Bool) }
extension KeychainItem: KeychainQuestions {
    @available(macOS, deprecated: 10.10)
    fileprivate func allow(_ on: Bool) { SecKeychainSetUserInteractionAllowed(on) }
}
