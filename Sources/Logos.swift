import AppKit

/// A brand's logo, in one color, for the badge of a code that has no picture of its own.
struct Logo {
    let glyph: NSImage
    let color: NSColor
    /// White would be lost on this color.
    let isLight: Bool
}

/// The logos a build may carry (see Tools/logos.py). Builds without them show letters.
struct LogoPack: Decodable {
    private let names: [String: Int]
    private let logos: [[String]]

    static var url: URL? { Bundle.main.url(forResource: "logos", withExtension: "json") }

    /// Finds a logo for each title. Reads the whole pack and lets go of it again, so call it off the main thread.
    static func logos(for titles: Set<String>, in url: URL?) -> [String: Logo] {
        guard !titles.isEmpty, let url, let data = try? Data(contentsOf: url),
              let pack = try? JSONDecoder().decode(LogoPack.self, from: data) else { return [:] }
        return titles.reduce(into: [:]) { found, title in found[title] = pack.logo(for: title) }
    }

    func logo(for title: String) -> Logo? {
        guard let number = number(for: title), logos.indices.contains(number), logos[number].count == 2 else { return nil }
        return Self.draw(path: logos[number][1], hex: logos[number][0])
    }

    /// Words services add to their name that don't make them another service.
    private static let extras: Set<String> = [
        "account", "accounts", "app", "auth", "authentication", "login", "sso", "id", "2fa", "mfa", "totp", "otp",
        "com", "org", "net", "io", "co", "dev", "ai", "me", "inc", "llc", "ltd", "gmbh", "online", "dashboard", "console",
        "admin", "portal", "official", "secure", "security", "user", "web", "website",
    ]

    /// Only a clear match counts. A wrong logo is worse than a letter.
    func number(for title: String) -> Int? {
        // "Service:someone" is how some codes are labelled. An address says nothing about the service.
        let title = title.split(separator: ":").first.map(String.init) ?? title
        guard !title.contains("@") else { return nil }
        var words = Self.plain(title).split(separator: " ").map(String.init)
        if let number = find(words) { return number }
        if words.first == "www" { words.removeFirst() }
        while !words.isEmpty {
            if let number = find(words) { return number }
            guard Self.extras.contains(words.removeLast()) else { return nil }
        }
        return nil
    }

    private func find(_ words: [String]) -> Int? {
        words.isEmpty ? nil : names[words.joined(separator: " ")] ?? names[words.joined()]
    }

    /// The same as plain() in Tools/logos.py.
    static func plain(_ name: String) -> String {
        name.lowercased().replacingOccurrences(of: "&", with: " and ").folding(options: .diacriticInsensitive, locale: nil)
            .components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }.joined(separator: " ")
    }

    private static func draw(path: String, hex: String) -> Logo? {
        guard hex.count == 6, let value = Int(hex, radix: 16),
              path.unicodeScalars.allSatisfy({ $0.isASCII && $0 != "\"" && $0 != "<" && $0 != "&" }) else { return nil }
        let svg = "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"24\" height=\"24\" viewBox=\"0 0 24 24\"><path d=\"\(path)\"/></svg>"
        let side = 96
        guard let vector = NSImage(data: Data(svg.utf8)), vector.isValid,
              let board = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
                                    space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: board, flipped: false)
        vector.draw(in: NSRect(x: 0, y: 0, width: side, height: side))
        NSGraphicsContext.restoreGraphicsState()
        guard let drawn = board.makeImage() else { return nil }
        let glyph = NSImage(cgImage: drawn, size: NSSize(width: 16, height: 16))
        glyph.isTemplate = true
        let parts = [value >> 16 & 255, value >> 8 & 255, value & 255].map { Double($0) / 255 }
        let light = zip(parts, [0.2126, 0.7152, 0.0722]).reduce(0) { $0 + pow($1.0, 2.2) * $1.1 }
        return Logo(glyph: glyph, color: NSColor(srgbRed: parts[0], green: parts[1], blue: parts[2], alpha: 1), isLight: light > 0.5)
    }
}
