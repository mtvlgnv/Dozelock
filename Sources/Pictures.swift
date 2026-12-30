import AppKit

/// A small square picture shown instead of an account's letter.
struct Picture {
    let data: Data
    let image: NSImage

    static let side = 128

    init?(data: Data) {
        guard let image = NSImage(data: data), image.isValid else { return nil }
        self.data = data
        self.image = image
    }

    /// Fits any image to the badge. A logo with see-through parts is placed on white with some room
    /// around it, and anything else fills the circle.
    init?(shrinking original: NSImage) {
        guard original.isValid, original.size.width > 0, original.size.height > 0,
              let board = CGContext(data: nil, width: Self.side, height: Self.side, bitsPerComponent: 8, bytesPerRow: 0,
                                    space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let full = CGFloat(Self.side), size = original.size
        func draw(width: CGFloat) {
            let height = width * size.height / size.width
            original.draw(in: NSRect(x: (full - width) / 2, y: (full - height) / 2, width: width, height: height),
                          from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: false,
                          hints: [.interpolation: NSImageInterpolation.high.rawValue])
        }
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(cgContext: board, flipped: false)
        draw(width: size.width < size.height ? full : full * size.width / size.height)
        if Self.hasHoles(board) {
            board.setFillColor(.white)
            board.fill(CGRect(x: 0, y: 0, width: full, height: full))
            // The diagonal of the logo has to fit inside the circle.
            draw(width: full * 0.92 * size.width / hypot(size.width, size.height))
        }
        guard let drawn = board.makeImage(),
              let png = NSBitmapImageRep(cgImage: drawn).representation(using: .png, properties: [:]) else { return nil }
        self.init(data: png)
    }

    /// Looks inside the circle only, so an app icon's rounded corners don't count.
    private static func hasHoles(_ board: CGContext) -> Bool {
        guard let bytes = board.data?.assumingMemoryBound(to: UInt8.self) else { return false }
        let center = Double(side) / 2
        var holes = 0
        for y in stride(from: 0, to: side, by: 2) {
            for x in stride(from: 0, to: side, by: 2) where hypot(Double(x) - center, Double(y) - center) < center * 0.9 {
                if bytes[y * board.bytesPerRow + x * 4 + 3] < 128 { holes += 1 }
            }
        }
        return holes > 60
    }
}

/// Keeps pictures as small files inside the app's own container.
struct PictureFolder {
    /// nil keeps nothing, for made-up accounts.
    var url: URL?

    static var standard: PictureFolder {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        return PictureFolder(url: support?.appending(path: "Dozelock/Pictures", directoryHint: .isDirectory))
    }

    private func file(_ id: UUID) -> URL? { url?.appending(path: "\(id.uuidString).png") }

    func load(_ id: UUID) -> Picture? {
        file(id).flatMap { try? Data(contentsOf: $0) }.flatMap(Picture.init(data:))
    }

    func save(_ picture: Picture?, for id: UUID) throws {
        guard let url, let file = file(id) else { return }
        guard let picture else {
            if FileManager.default.fileExists(atPath: file.path) { try FileManager.default.removeItem(at: file) }
            return
        }
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        try picture.data.write(to: file, options: .atomic)
    }
}
