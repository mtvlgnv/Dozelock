import CoreImage
import Foundation

var failures = 0
func check(_ name: String, _ ok: Bool, _ detail: @autoclosure () -> String = "") {
    print(ok ? "  ok    \(name)" : "  FAIL  \(name) \(detail())")
    if !ok { failures += 1 }
}
func fails(_ text: String) -> ImportError? {
    do { _ = try Importer.parse(text); return nil } catch { return error as? ImportError }
}

print("RFC 6238 test vectors")
let seed = "1234567890"
func rfc(_ algorithm: OTPAlgorithm, _ length: Int) -> Account {
    let secret = Data(String(repeating: seed, count: 7).utf8.prefix(length))
    return Account(issuer: "", name: "", secret: secret, algorithm: algorithm, digits: 8)
}
let vectors: [(Double, String, String, String)] = [
    (59, "94287082", "46119246", "90693936"),
    (1_111_111_109, "07081804", "68084774", "25091201"),
    (1_111_111_111, "14050471", "67062674", "99943326"),
    (1_234_567_890, "89005924", "91819424", "93441116"),
    (2_000_000_000, "69279037", "90698825", "38618901"),
    (20_000_000_000, "65353130", "77737706", "47863826"),
]
for (time, s1, s256, s512) in vectors {
    let date = Date(timeIntervalSince1970: time)
    for (account, want) in [(rfc(.sha1, 20), s1), (rfc(.sha256, 32), s256), (rfc(.sha512, 64), s512)] {
        let got = account.code(at: date)
        check("t=\(Int(time)) \(account.algorithm)", got == want, "got \(got), want \(want)")
    }
}

print("Timing")
let six = Account(issuer: "", name: "", secret: Data(seed.utf8))
check("30 s left at the start of a window", six.secondsLeft(at: Date(timeIntervalSince1970: 60)) == 30)
check("1 s left at the end of a window", six.secondsLeft(at: Date(timeIntervalSince1970: 89.9)) == 1)

print("Lucky codes")
for code in ["777777", "000000", "012345", "456789", "543210", "481481", "777222", "121212", "77777777", "12345678", "48214821"] { check(code, isLucky(code)) }
for code in ["123456".replacing("6", with: "7"), "135791", "777778", "901234", "481184", "123", "20304050"] { check("not \(code)", !isLucky(code)) }
check("about 1 in 840", (0..<1_000_000).count { isLucky(String(repeating: "0", count: 6 - String($0).count) + String($0)) } == 1190)

print("otpauth links")
let one = try Importer.parse("otpauth://totp/ACME%20Co:jo@example.com?secret=GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ&issuer=ACME%20Co&digits=8&period=60&algorithm=SHA256").accounts[0]
check("fields", one.issuer == "ACME Co" && one.name == "jo@example.com" && one.digits == 8 && one.period == 60 && one.algorithm == .sha256, "\(one)")
check("secret", one.secret == Data((seed + seed).utf8))
check("web links rejected", fails("https://example.com") == .notAnAuthenticatorCode)
check("bad key rejected", fails("otpauth://totp/x?secret=0189!") == .badKey)
check("zero period rejected", fails("otpauth://totp/x?secret=GEZDGNBVGY3TQOJQ&period=0") == .damaged)
check("counter-based rejected", fails("otpauth://hotp/x?secret=GEZDGNBVGY3TQOJQ&counter=1") == .onlyCounterBased)
check("setup key with spaces", Importer.setupKey("gezd gnbv gy3t qojq")?.secret == Data(seed.utf8))
check("ordinary text is not a key", Importer.setupKey("hello, world! 0189") == nil)

print("Google Authenticator export (made by make_export.py, an independent encoder)")
let lines = try String(contentsOfFile: CommandLine.arguments[1], encoding: .utf8).split(separator: "\n").map(String.init)
let link = lines[0], when = Double(lines[1])!, wanted = lines[2...].map { $0.components(separatedBy: "|") }
func verify(_ result: ImportResult, _ label: String) {
    check("\(label): \(wanted.count) accounts, 1 skipped", result.accounts.count == wanted.count && result.skipped == 1, "\(result.accounts.count), \(result.skipped)")
    check("\(label): batch 2 of 3", result.batch == .init(id: 777, index: 1, size: 3), "\(String(describing: result.batch))")
    for (account, want) in zip(result.accounts, wanted) {
        let got = [account.issuer, account.name, account.code(at: Date(timeIntervalSince1970: when))]
        check("\(label): \(want[0]) \(want[1])", got == want, "got \(got), want \(want)")
    }
}
verify(try Importer.parse(link), "link")
let filter = CIFilter(name: "CIQRCodeGenerator")!
filter.setValue(Data(link.utf8), forKey: "inputMessage")
let picture = filter.outputImage!.transformed(by: .init(scaleX: 5, y: 5))
let scanned = QR.read(CIContext().createCGImage(picture, from: picture.extent)!)
check("QR image reads back", scanned == [link])
if let text = scanned.first { verify(try Importer.parse(text), "QR") }
let cut = link.components(separatedBy: "data=")[0] + "data=" + link.components(separatedBy: "data=")[1].prefix(40)
check("truncated export rejected", fails(cut) == .damaged)

try storageChecks()
cameraChecks()
logoChecks(URL(filePath: CommandLine.arguments[3]))

print(failures == 0 ? "\nAll passed" : "\n\(failures) FAILED")
exit(failures == 0 ? 0 : 1)
