import AppKit

/// Matching names to logos. The full pack is checked too, if it is there.
func logoChecks(_ full: URL) {
    print("Logos")
    let square = "M2 2h20v20H2z"
    let made: [String: Any] = ["names": ["github": 0, "amazon web services": 1, "aws": 1, "revenuecat": 2, "square": 3, "apple": 0, "crypto com": 2, "cafe": 3, "broken": 4],
                               "logos": [["181717", square], ["FFE000", square], ["F2545B", square], ["000000", square], ["zzz", "\"><script>"]]]
    let pack = try! JSONDecoder().decode(LogoPack.self, from: JSONSerialization.data(withJSONObject: made))
    let same: [(String, Int?)] = [
        ("GitHub", 0), ("github.com", 0), ("www.github.com", 0), ("GitHub:alex", 0), ("GitHub Accounts", 0), ("AWS", 1), ("Amazon Web Services", 1),
        ("Revenue Cat", 2), ("Crypto.com", 2), ("Café", 3), ("Square", 3),
        ("Square Enix", nil), ("Applebee", nil), ("Apple Pie Shop", nil), ("alex@github.com", nil), ("My GitHub", nil), ("", nil), (":", nil), ("Login", nil),
    ]
    for (title, want) in same { check("“\(title)” \(want == nil ? "keeps its letter" : "finds its logo")", pack.number(for: title) == want, "\(String(describing: pack.number(for: title)))") }
    check("white on dark, black on light", pack.logo(for: "GitHub")?.isLight == false && pack.logo(for: "AWS")?.isLight == true)
    check("a damaged logo is left out", pack.logo(for: "Broken") == nil)
    check("no pack, no logos", LogoPack.logos(for: ["GitHub"], in: nil).isEmpty)

    guard FileManager.default.fileExists(atPath: full.path) else { return print("  info  no full pack here") }
    let titles: Set = ["Google", "GitHub", "Stripe", "Cloudflare", "Discord", "Notion", "Figma", "Amazon Web Services", "Facebook", "Instagram", "npm", "Hetzner", "Namecheap", "LinkedIn", "Microsoft", "X"]
    let start = Date.now, found = LogoPack.logos(for: titles, in: full), took = Date.now.timeIntervalSince(start)
    check("the full pack has \(titles.count) everyday services (\(Int(took * 1000)) ms)", found.count == titles.count, "\(titles.subtracting(found.keys))")
    func ink(_ logo: Logo) -> Double {
        guard let image = logo.glyph.cgImage(forProposedRect: nil, context: nil, hints: nil), let data = image.dataProvider?.data as Data? else { return 0 }
        return Double(stride(from: 3, to: data.count, by: 4).filter { data[$0] > 127 }.count) / Double(image.width * image.height)
    }
    let odd = found.filter { !(0.08...0.97).contains(ink($0.value)) }.keys
    check("and each one draws something", odd.isEmpty, "\(odd)")
}
