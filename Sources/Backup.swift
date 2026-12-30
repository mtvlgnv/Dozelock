import CommonCrypto
import CryptoKit
import Foundation

/// A password-protected copy of the accounts, in one file. Only Apple's own encryption is used:
/// PBKDF2 turns the password into a key and AES-GCM seals the contents with it.
enum Backup {
    struct Contents: Codable, Equatable {
        var accounts: [Account]
        /// By account id.
        var pictures: [String: Data] = [:]
    }

    enum Failure: LocalizedError, Equatable {
        case notABackup, tooNew, wrongPassword, noRandomness
        var errorDescription: String? {
            switch self {
            case .notABackup: "That isn’t a Dozelock backup."
            case .tooNew: "That backup was made by a newer Dozelock. Update the app first."
            case .wrongPassword: "Wrong password, or the file is damaged."
            case .noRandomness: "macOS couldn’t make a safe key. Try again."
            }
        }
    }

    static let fileExtension = "dozelock"
    static let shortestPassword = 8

    private struct File: Codable {
        var format = "Dozelock backup"
        var version = 1
        var rounds: UInt32 = 600_000
        var salt: Data
        var sealed: Data
    }

    static func seal(_ contents: Contents, password: String) throws -> Data {
        var salt = Data(count: 16)
        guard salt.withUnsafeMutableBytes({ SecRandomCopyBytes(kSecRandomDefault, 16, $0.baseAddress!) }) == errSecSuccess
        else { throw Failure.noRandomness }
        var file = File(salt: salt, sealed: Data())
        let box = try AES.GCM.seal(JSONEncoder().encode(contents), using: key(password, file))
        guard let sealed = box.combined else { throw Failure.noRandomness }
        file.sealed = sealed
        return try JSONEncoder().encode(file)
    }

    static func open(_ data: Data, password: String) throws -> Contents {
        let file = try check(data)
        guard let box = try? AES.GCM.SealedBox(combined: file.sealed),
              let plain = try? AES.GCM.open(box, using: key(password, file)) else { throw Failure.wrongPassword }
        guard let contents = try? JSONDecoder().decode(Contents.self, from: plain) else { throw Failure.notABackup }
        return contents
    }

    /// Whether this could be opened at all, before anyone types a password.
    static func isBackup(_ data: Data) throws { _ = try check(data) }

    private static func check(_ data: Data) throws -> File {
        guard let file = try? JSONDecoder().decode(File.self, from: data), file.format == "Dozelock backup"
        else { throw Failure.notABackup }
        guard file.version == 1 else { throw Failure.tooNew }
        // Too few rounds would make a weak file look fine, and too many would freeze the app.
        guard (100_000...10_000_000).contains(file.rounds), file.salt.count >= 16 else { throw Failure.notABackup }
        return file
    }

    private static func key(_ password: String, _ file: File) throws -> SymmetricKey {
        // The same letters can be stored in different ways, so settle on one.
        let password = Array(password.precomposedStringWithCanonicalMapping.utf8CString.dropLast())
        var key = [UInt8](repeating: 0, count: 32)
        let status = file.salt.withUnsafeBytes { salt in
            CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), password, password.count,
                                 salt.bindMemory(to: UInt8.self).baseAddress, salt.count,
                                 CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), file.rounds, &key, key.count)
        }
        guard status == kCCSuccess else { throw Failure.wrongPassword }
        return SymmetricKey(data: key)
    }
}
