// Draws the QR code App Review imports: a Google Authenticator export with three made-up accounts.
// xcrun swift Tools/review-qr.swift picture.png
import AppKit
import CoreImage

func number(_ field: UInt8, _ value: UInt8) -> Data { Data([field << 3, value]) }
func block(_ field: UInt8, _ data: Data) -> Data { Data([field << 3 | 2, UInt8(data.count)]) + data }
var export = Data()
for (issuer, name, secret) in [("Paperkite", "sam@example.com", "review-one"), ("Tidepool Cloud", "sam@example.com", "review-two"), ("Moonpost", "team@example.com", "review-three")] {
    export += block(1, block(1, Data(secret.utf8)) + block(2, Data("\(issuer):\(name)".utf8)) + block(3, Data(issuer.utf8)) + number(4, 1) + number(5, 1) + number(6, 2))
}
export += number(2, 1) + number(3, 1) + number(4, 0)
let link = "otpauth-migration://offline?data=" + export.base64EncodedString().addingPercentEncoding(withAllowedCharacters: .alphanumerics)!
let code = CIFilter(name: "CIQRCodeGenerator", parameters: ["inputMessage": Data(link.utf8), "inputCorrectionLevel": "M"])!.outputImage!
let step = 16.0, picture = code.transformed(by: .init(scaleX: step, y: step)), room = 4 * step
let paper = CIImage(color: .white).cropped(to: picture.extent.insetBy(dx: -room, dy: -room))
let drawn = CIContext().createCGImage(picture.composited(over: paper), from: paper.extent)!
try NSBitmapImageRep(cgImage: drawn).representation(using: .png, properties: [:])!.write(to: URL(filePath: CommandLine.arguments[1]))
