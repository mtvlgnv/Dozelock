import CryptoKit
import Foundation

// MARK: - Accounts and code generation

enum OTPAlgorithm: String, Codable {
    case sha1, sha256, sha512, md5
}

struct Account: Codable, Identifiable, Hashable {
    var id = UUID()
    var issuer: String
    var name: String
    var secret: Data
    var algorithm: OTPAlgorithm = .sha1
    var digits = 6
    var period = 30

    /// What the row shows in bold. Falls back to the account name when there is no issuer.
    var title: String { issuer.isEmpty ? (name.isEmpty ? "Untitled" : name) : issuer }
    var subtitle: String { issuer.isEmpty ? "" : name }

    /// RFC 6238 code for the given moment.
    func code(at date: Date) -> String {
        let counter = UInt64(max(0, date.timeIntervalSince1970)) / UInt64(period)
        let message = withUnsafeBytes(of: counter.bigEndian) { Data($0) }
        let mac: [UInt8]
        switch algorithm {
        case .sha1: mac = Self.hmac(Insecure.SHA1.self, secret, message)
        case .sha256: mac = Self.hmac(SHA256.self, secret, message)
        case .sha512: mac = Self.hmac(SHA512.self, secret, message)
        case .md5: mac = Self.hmac(Insecure.MD5.self, secret, message)
        }
        // MD5 is only 16 bytes long, so keep the 4-byte window inside the digest.
        let offset = min(Int(mac[mac.count - 1] & 0x0F), mac.count - 4)
        let value = (UInt32(mac[offset] & 0x7F) << 24) | (UInt32(mac[offset + 1]) << 16)
            | (UInt32(mac[offset + 2]) << 8) | UInt32(mac[offset + 3])
        let modulus = (0..<digits).reduce(UInt64(1)) { n, _ in n * 10 }
        let text = String(UInt64(value) % modulus)
        return String(repeating: "0", count: max(0, digits - text.count)) + text
    }

    /// Seconds until the current code changes, in 1...period.
    func secondsLeft(at date: Date) -> Int {
        period - Int(max(0, date.timeIntervalSince1970)) % period
    }

    func isSameLogin(as other: Account) -> Bool {
        secret == other.secret && issuer == other.issuer && name == other.name
    }

    private static func hmac<H: HashFunction>(_: H.Type, _ key: Data, _ message: Data) -> [UInt8] {
        Array(HMAC<H>.authenticationCode(for: message, using: SymmetricKey(data: key)))
    }
}

/// "123456" -> "123 456", "12345678" -> "1234 5678"
func spaced(_ code: String) -> String {
    let half = code.index(code.startIndex, offsetBy: code.count / 2)
    return code[..<half] + " " + code[half...]
}

/// Whether a code is a treat to look at, like 777777, 012345, 481 481, 777 222 or 121212. About 1 in 840 is.
func isLucky(_ code: String) -> Bool {
    let digits = code.compactMap(\.wholeNumberValue)
    guard digits.count >= 6 else { return false }
    let steps = Set(zip(digits, digits.dropFirst()).map { $1 - $0 })
    if steps.count == 1, abs(steps.first!) <= 1 { return true }
    let left = Array(digits[..<(digits.count / 2)]), right = Array(digits[(digits.count / 2)...])
    if left == right || (Set(left).count == 1 && Set(right).count == 1) { return true }
    return digits.indices.dropFirst(2).allSatisfy { digits[$0] == digits[$0 - 2] }
}

// MARK: - Base32

enum Base32 {
    static func decode(_ text: String) -> Data? {
        var buffer: UInt32 = 0
        var bits = 0
        var out = Data()
        for scalar in text.uppercased().unicodeScalars {
            let value: UInt32
            switch scalar {
            case "A"..."Z": value = scalar.value - 65
            case "2"..."7": value = scalar.value - 50 + 26
            case " ", "-", "=", "\n", "\r", "\t": continue
            default: return nil
            }
            buffer = (buffer << 5) | value
            bits += 5
            if bits >= 8 {
                bits -= 8
                out.append(UInt8((buffer >> UInt32(bits)) & 0xFF))
                buffer &= (1 << UInt32(bits)) - 1
            }
        }
        return out.isEmpty ? nil : out
    }
}

// MARK: - Importing

enum ImportError: LocalizedError, Equatable {
    case notAnAuthenticatorCode, damaged, badKey, onlyCounterBased

    var errorDescription: String? {
        switch self {
        case .notAnAuthenticatorCode: "That isn’t an authenticator code."
        case .damaged: "That export couldn’t be read. Try scanning it again."
        case .badKey: "That setup key isn’t valid. Check it for typos."
        case .onlyCounterBased: "Counter-based codes aren’t supported, only time-based ones."
        }
    }
}

struct ImportResult {
    struct Batch: Equatable { var id: Int; var index: Int; var size: Int }
    var accounts: [Account] = []
    /// Counter-based (HOTP) entries that were left out.
    var skipped = 0
    /// Set when the export spans several QR codes.
    var batch: Batch?
}

enum Importer {
    /// Accepts a Google Authenticator export link or a standard otpauth:// link.
    static func parse(_ text: String) throws -> ImportResult {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URLComponents(string: text) else { throw ImportError.notAnAuthenticatorCode }
        switch url.scheme?.lowercased() {
        case "otpauth-migration": return try migration(url)
        case "otpauth": return try single(url)
        default: throw ImportError.notAnAuthenticatorCode
        }
    }

    /// A bare setup key, as sites show under "can't scan the QR code?".
    static func setupKey(_ text: String) -> Account? {
        let key = text.filter { !$0.isWhitespace && $0 != "-" }
        guard key.count >= 16, key.count <= 256, let secret = Base32.decode(key) else { return nil }
        return Account(issuer: "New account", name: "", secret: secret)
    }

    private static func single(_ url: URLComponents) throws -> ImportResult {
        guard url.host?.lowercased() == "totp" else {
            throw url.host?.lowercased() == "hotp"
                ? ImportError.onlyCounterBased : ImportError.notAnAuthenticatorCode
        }
        var query: [String: String] = [:]
        for item in url.queryItems ?? [] { query[item.name.lowercased()] = item.value }
        guard let secret = query["secret"].flatMap(Base32.decode) else { throw ImportError.badKey }
        let label = String(url.path.drop { $0 == "/" })
        let (issuer, name) = names(issuer: query["issuer"] ?? "", label: label)
        let digits = query["digits"].flatMap { Int($0) } ?? 6
        let period = query["period"].flatMap { Int($0) } ?? 30
        guard (6...8).contains(digits), (5...3600).contains(period) else { throw ImportError.damaged }
        let algorithm: OTPAlgorithm
        if let raw = query["algorithm"], !raw.isEmpty {
            guard let known = OTPAlgorithm(rawValue: raw.lowercased().replacingOccurrences(of: "-", with: ""))
            else { throw ImportError.damaged }
            algorithm = known
        } else {
            algorithm = .sha1
        }
        return ImportResult(accounts: [
            Account(issuer: issuer, name: name, secret: secret,
                    algorithm: algorithm, digits: digits, period: period)
        ])
    }

    /// otpauth-migration://offline?data=<base64 protobuf>
    private static func migration(_ url: URLComponents) throws -> ImportResult {
        guard var base64 = url.queryItems?.first(where: { $0.name == "data" })?.value else {
            throw ImportError.damaged
        }
        base64 = base64.replacingOccurrences(of: " ", with: "+")
        while base64.count % 4 != 0 { base64 += "=" }
        guard let data = Data(base64Encoded: base64) else { throw ImportError.damaged }

        var result = ImportResult()
        var size = 1, index = 0, id = 0
        for field in try Protobuf.fields(data) {
            switch (field.number, field.value) {
            case (1, .bytes(let entry)):
                if let account = try migrationEntry(entry) {
                    result.accounts.append(account)
                } else {
                    result.skipped += 1
                }
            case (3, .varint(let v)): size = Int(truncatingIfNeeded: v)
            case (4, .varint(let v)): index = Int(truncatingIfNeeded: v)
            case (5, .varint(let v)): id = Int(truncatingIfNeeded: v)
            default: break
            }
        }
        if size > 1 { result.batch = .init(id: id, index: index, size: size) }
        if result.accounts.isEmpty {
            throw result.skipped > 0 ? ImportError.onlyCounterBased : ImportError.damaged
        }
        return result
    }

    /// Returns nil for counter-based entries.
    private static func migrationEntry(_ data: Data) throws -> Account? {
        var secret = Data(), label = "", issuer = ""
        var algorithm = OTPAlgorithm.sha1, digits = 6, counterBased = false
        for field in try Protobuf.fields(data) {
            switch (field.number, field.value) {
            case (1, .bytes(let v)): secret = v
            case (2, .bytes(let v)): label = String(decoding: v, as: UTF8.self)
            case (3, .bytes(let v)): issuer = String(decoding: v, as: UTF8.self)
            case (4, .varint(let v)): algorithm = [2: .sha256, 3: .sha512, 4: .md5][v] ?? .sha1
            case (5, .varint(let v)): digits = v == 2 ? 8 : 6
            case (6, .varint(let v)): counterBased = v == 1
            default: break
            }
        }
        if counterBased { return nil }
        guard !secret.isEmpty else { throw ImportError.damaged }
        let (cleanIssuer, name) = names(issuer: issuer, label: label)
        return Account(issuer: cleanIssuer, name: name, secret: secret, algorithm: algorithm, digits: digits)
    }

    /// Labels often repeat the issuer ("GitHub:me"). Split it off so it isn't shown twice.
    private static func names(issuer: String, label: String) -> (issuer: String, name: String) {
        let trim = { (s: Substring) in s.trimmingCharacters(in: .whitespaces) }
        let issuer = trim(issuer[...])
        guard let colon = label.firstIndex(of: ":") else { return (issuer, trim(label[...])) }
        let prefix = trim(label[..<colon])
        let rest = trim(label[label.index(after: colon)...])
        if issuer.isEmpty { return (prefix, rest) }
        return prefix.caseInsensitiveCompare(issuer) == .orderedSame ? (issuer, rest) : (issuer, trim(label[...]))
    }
}

/// Just enough of the protobuf wire format to read a Google Authenticator export.
enum Protobuf {
    enum Value { case varint(UInt64), bytes(Data), other }

    static func fields(_ data: Data) throws -> [(number: Int, value: Value)] {
        let bytes = [UInt8](data)
        var i = 0
        func varint() throws -> UInt64 {
            var value: UInt64 = 0, shift: UInt64 = 0
            while i < bytes.count, shift < 64 {
                let byte = bytes[i]
                i += 1
                value |= UInt64(byte & 0x7F) << shift
                if byte & 0x80 == 0 { return value }
                shift += 7
            }
            throw ImportError.damaged
        }
        func skip(_ count: Int) throws {
            guard count <= bytes.count - i else { throw ImportError.damaged }
            i += count
        }
        var out: [(number: Int, value: Value)] = []
        while i < bytes.count {
            let key = try varint()
            let number = Int(truncatingIfNeeded: key >> 3)
            switch key & 7 {
            case 0: out.append((number, .varint(try varint())))
            case 2:
                guard let length = Int(exactly: try varint()) else { throw ImportError.damaged }
                let start = i
                try skip(length)
                out.append((number, .bytes(Data(bytes[start..<i]))))
            case 1: try skip(8); out.append((number, .other))
            case 5: try skip(4); out.append((number, .other))
            default: throw ImportError.damaged
            }
        }
        return out
    }
}
