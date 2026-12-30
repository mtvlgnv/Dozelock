// Moving, backing up and restoring accounts, on made-up places that can fail on purpose.
import AppKit
import Carbon.HIToolbox

final class FakePlace: Place {
    var data: Data?
    var needsPermission = false, breaksOnRead = false, breaksOnWrite = false, garbles = false
    init(_ data: Data? = nil) { self.data = data }

    func read(asking: Bool) throws -> Data? {
        if breaksOnRead { throw Vault.Failure.keychain(errSecNotAvailable) }
        if needsPermission, !asking, data != nil { throw Vault.Failure.needsPermission }
        return data
    }
    func write(_ new: Data) throws {
        if breaksOnWrite { throw Vault.Failure.keychain(errSecDiskFull) }
        data = garbles ? try JSONEncoder().encode(Saved()) : new
    }
    func erase() { data = nil }
}

func problem(_ work: () throws -> Void) -> Error? { do { try work(); return nil } catch { return error } }

func storageChecks() throws {
    let accounts = [Account(issuer: "GitHub", name: "octo", secret: Data("one".utf8)),
                    Account(issuer: "Банк", name: "Иван", secret: Data([0, 255, 7]), algorithm: .sha512, digits: 8, period: 60)]
    let old = try JSONEncoder().encode(accounts)

    print("Moving accounts")
    var home = FakePlace(), first = FakePlace(old)
    func start(_ earlier: Data?) { home = FakePlace(); first = FakePlace(earlier); Vault.home = home; Vault.earlier = [FakePlace(), first] }
    start(nil)
    check("nothing saved yet", try Vault.load() == Saved())
    check("and looking stores nothing", home.data == nil)
    start(old)
    check("the first version's list is read", try Vault.load() == Saved(accounts: accounts))
    check("the old copy stays at first", first.data == old && home.data != nil)
    check("the next start reads the new place", try Vault.load() == Saved(accounts: accounts))
    check("and only then removes the old copy", first.data == nil)
    start(old); first.needsPermission = true
    check("asks before opening a guarded place", problem { _ = try Vault.load() } as? Vault.Failure == .needsPermission)
    check("nothing is moved without permission", home.data == nil && first.data == old)
    check("moves with permission", try Vault.load(asking: true) == Saved(accounts: accounts))
    start(old); home.breaksOnWrite = true
    check("a failed write is reported", problem { _ = try Vault.load() } != nil)
    check("a failed write leaves the old copy", first.data == old)
    start(old); home.garbles = true
    check("a copy that doesn't match is refused", problem { _ = try Vault.load() } as? Vault.Failure == .badCopy)
    check("a copy that doesn't match leaves the old one", first.data == old && home.data == nil)
    start(old); home.data = Data("x".utf8); home.breaksOnRead = true
    check("a broken new place never falls back to old accounts", problem { _ = try Vault.load() } != nil && first.data == old)
    start(old); home.data = Data("junk".utf8)
    check("junk in the new place is reported, not replaced", problem { _ = try Vault.load() } != nil && home.data == Data("junk".utf8) && first.data == old)
    start(old); try Vault.save(Saved(accounts: [accounts[1]], isLocked: true))
    check("newer accounts win over old ones", try Vault.load() == Saved(accounts: [accounts[1]], isLocked: true))

    start(old); try Vault.save(Saved())
    check("an empty new place never removes old accounts", try Vault.load() == Saved() && first.data == old)

    print("Backups")
    let contents = Backup.Contents(accounts: accounts, pictures: [accounts[0].id.uuidString: Data([1, 2, 3])])
    let password = "pässword 🔒", file = try Backup.seal(contents, password: password)
    check("opens with its password", try Backup.open(file, password: password) == contents)
    check("the same password typed another way works", try Backup.open(file, password: password.decomposedStringWithCanonicalMapping) == contents)
    check("a wrong password is refused", problem { _ = try Backup.open(file, password: "pässword") } as? Backup.Failure == .wrongPassword)
    check("no names or keys can be seen in the file", ["GitHub", "octo", "one", accounts[0].secret.base64EncodedString()].allSatisfy { !String(decoding: file, as: UTF8.self).contains($0) })
    check("two backups never look the same", try Backup.seal(contents, password: password) != file)
    var fields = try JSONSerialization.jsonObject(with: file) as! [String: Any]
    func changed(_ key: String, _ value: Any) -> Data { var f = fields; f[key] = value; return try! JSONSerialization.data(withJSONObject: f) }
    var sealed = Data(base64Encoded: fields["sealed"] as! String)!
    sealed[sealed.count / 2] ^= 1
    check("one changed bit is noticed", problem { _ = try Backup.open(changed("sealed", sealed.base64EncodedString()), password: password) } as? Backup.Failure == .wrongPassword)
    check("a weakened file is refused", problem { _ = try Backup.open(changed("rounds", 1), password: password) } as? Backup.Failure == .notABackup)
    check("a newer format is explained", problem { try Backup.isBackup(changed("version", 2)) } as? Backup.Failure == .tooNew)
    check("other files are refused", problem { try Backup.isBackup(Data("hello".utf8)) } as? Backup.Failure == .notABackup)
    fields = [:]
    if CommandLine.arguments.count > 2 { try file.write(to: URL(fileURLWithPath: CommandLine.arguments[2])) }

    print("Pictures")
    func drawn(_ width: Int, _ height: Int, _ draw: (CGContext) -> Void) -> NSImage {
        let board = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        draw(board)
        return NSImage(cgImage: board.makeImage()!, size: NSSize(width: width, height: height))
    }
    func color(_ picture: Picture?, _ x: Int, _ y: Int) -> [Int] {
        guard let c = picture.flatMap({ NSBitmapImageRep(data: $0.data)?.colorAt(x: x, y: y) }) else { return [] }
        return [c.redComponent, c.greenComponent, c.blueComponent, c.alphaComponent].map { Int(($0 * 10).rounded()) }
    }
    // Red on the left third, blue in the middle, red on the right.
    let wide = Picture(shrinking: drawn(900, 300) { b in
        b.setFillColor(.init(red: 1, green: 0, blue: 0, alpha: 1)); b.fill(CGRect(x: 0, y: 0, width: 900, height: 300))
        b.setFillColor(.init(red: 0, green: 0, blue: 1, alpha: 1)); b.fill(CGRect(x: 300, y: 0, width: 300, height: 300))
    })
    check("a wide photo is cropped to its middle", [4, 123].allSatisfy { color(wide, $0, 64)[0] == 0 && color(wide, $0, 64)[2] == 10 }, "\(color(wide, 4, 64))")
    let logo = Picture(shrinking: drawn(200, 200) { b in
        b.setFillColor(.init(red: 0, green: 0, blue: 0, alpha: 1)); b.fill(CGRect(x: 80, y: 0, width: 40, height: 200))
    })
    check("a see-through logo is placed on white", color(logo, 20, 64) == [10, 10, 10, 10] && color(logo, 64, 64) == [0, 0, 0, 10], "\(color(logo, 20, 64)) \(color(logo, 64, 64))")
    check("pictures are stored small", (wide?.data.count ?? .max) < 20_000 && wide?.image.size.width == 128)
    check("something that isn't a picture is refused", Picture(data: Data("no".utf8)) == nil)
    let temporary = FileManager.default.temporaryDirectory.appending(path: "dozelock-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: temporary) }
    let folder = PictureFolder(url: temporary), id = UUID()
    try folder.save(wide, for: id)
    check("a picture survives a restart", folder.load(id)?.data == wide?.data)
    try folder.save(nil, for: id)
    check("a removed picture is gone", try folder.load(id) == nil && FileManager.default.contentsOfDirectory(atPath: temporary.path).isEmpty)

    print("Shortcuts")
    check("the usual one reads ⌃⌥K", Shortcut.standard.label == "⌃⌥K", Shortcut.standard.label)
    check("symbols come in the Mac's order", Shortcut(key: UInt32(kVK_Space), modifiers: UInt32(cmdKey | shiftKey | optionKey | controlKey)).label == "⌃⌥⇧⌘Space")
    check("a plain key is refused", !Shortcut(key: UInt32(kVK_ANSI_K), modifiers: UInt32(shiftKey)).isSafe && Shortcut.standard.isSafe)
    check("macOS's own shortcuts are recognized", Shortcut(key: UInt32(kVK_ANSI_3), modifiers: UInt32(cmdKey | shiftKey)).isTakenBySystem && !Shortcut.standard.isTakenBySystem)
}
