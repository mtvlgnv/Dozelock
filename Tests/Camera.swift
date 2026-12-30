// What a 720-line laptop camera makes of a phone held up to it, worked out in light:
// lens blur, exposure, clipping and noise.
import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation

struct FakeCamera {
    /// Light coming from each square, 0 or 1.
    private let squares: [Float]
    private let count: Int

    init(showing text: String) {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "L"
        let code = filter.outputImage!, count = Int(code.extent.width)
        var bytes = [UInt8](repeating: 0, count: count * count)
        let board = CGContext(data: &bytes, width: count, height: count, bitsPerComponent: 8, bytesPerRow: count,
                              space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0)!
        board.draw(CIContext().createCGImage(code, from: code.extent)!, in: CGRect(x: 0, y: 0, width: count, height: count))
        squares = bytes.map { $0 > 127 ? 1 : 0 }
        self.count = count
    }

    /// `pixels` is how wide one square of the code comes out.
    func frame(pixels: Double, blur: Double, exposure: Float, seed: Int) -> CIImage {
        let width = 1280, height = 720, side = Double(count) * pixels
        let angle = Double(seed % 5 - 2) * 0.035, c = cos(angle), s = sin(angle)
        let centerX = 640 + Double(seed) * 0.37, centerY = 360 + Double(seed) * 0.61
        var light = [Float](repeating: 0, count: width * height)
        for y in 0..<height {
            for x in 0..<width {
                var total: Float = 0
                for i in 0..<9 {
                    let dx = Double(x) + (Double(i % 3) + 0.5) / 3 - centerX, dy = Double(y) + (Double(i / 3) + 0.5) / 3 - centerY
                    let u = (dx * c + dy * s + side / 2) / side, v = (dy * c - dx * s + side / 2) / side
                    if u >= 0, v >= 0, u < 1, v < 1 {
                        total += squares[Int(v * Double(count)) * count + Int(u * Double(count))] * 0.97 + 0.03
                    } else {
                        // The rest of the phone's white screen, then a dim room.
                        total += u > -0.08 && u < 1.08 && v > -0.5 && v < 1.5 ? 1 : 0.12
                    }
                }
                light[y * width + x] = total / 9
            }
        }
        let reach = Int(ceil(blur * 3))
        let weights = (-reach...reach).map { Float(exp(-Double($0 * $0) / (2 * blur * blur))) }, sum = weights.reduce(0, +)
        for step in [1, width] {
            let before = light
            for i in reach * step..<light.count - reach * step {
                var total: Float = 0
                for k in -reach...reach { total += before[i + k * step] * weights[k + reach] }
                light[i] = total / sum
            }
        }
        var random = UInt64(seed + 1) &* 0x9E37_79B9_7F4A_7C15
        func noise() -> Float {
            random ^= random << 13; random ^= random >> 7; random ^= random << 17
            return Float(random >> 40) / Float(1 << 24) - 0.5
        }
        let bytes = light.map { value -> UInt8 in
            let seen = pow(min(1, (value * 0.95 + 0.05) * exposure), 1 / 2.2) + (noise() + noise() + noise()) * 0.024
            return UInt8(max(0, min(255, seen * 255)))
        }
        return CIImage(cgImage: CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: width,
                                        space: CGColorSpaceCreateDeviceGray(), bitmapInfo: [], provider: CGDataProvider(data: Data(bytes) as CFData)!,
                                        decode: nil, shouldInterpolate: false, intent: .defaultIntent)!)
    }
}

func cameraChecks() {
    print("Camera (a full export of ten accounts, 720 lines)")
    let entry = "ChQAESIzRFVmd4iZqrvM3e7/ABEiMxIbU2VydmljZTpzb21lb25lQGV4YW1wbGUuY29tGgdTZXJ2aWNlIAEoATAC"
    let text = "otpauth-migration://offline?data=" + String(repeating: entry, count: 10) + "%3D%3D"
    let camera = FakeCamera(showing: text)
    let cases: [(String, Double, Double, Float)] = [
        ("sharp and near", 3, 0.6, 1), ("far away", 2, 0.9, 1), ("out of focus", 3, 1.3, 1), ("bright screen", 3, 0.9, 2),
    ]
    var results = [(plain: Int, all: Int)](repeating: (0, 0), count: cases.count)
    let lock = NSLock()
    DispatchQueue.concurrentPerform(iterations: cases.count * 3) { i in
        let (_, pixels, blur, exposure) = cases[i / 3]
        let frame = QR.center(of: camera.frame(pixels: pixels, blur: blur, exposure: exposure, seed: i % 3 * 3 + 1))
        let found = QR.Look.allCases.map { QR.read(frame, $0) == [text] }
        lock.withLock {
            results[i / 3].plain += found[0] ? 1 : 0
            results[i / 3].all += found.contains(true) ? 1 : 0
        }
    }
    for (test, result) in zip(cases, results) {
        check("\(test.0): \(result.all) of 3 (\(result.plain) without the extra looks)", result.all == 3)
    }
}
