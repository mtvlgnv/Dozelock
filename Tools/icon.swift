// Draws the app icon from the same padlock the panel uses.
import SwiftUI

@main
enum Icon {
    @MainActor static func main() throws {
        let art = ZStack {
            RoundedRectangle(cornerRadius: 185, style: .continuous)
                .fill(LinearGradient(colors: [Color(red: 0.20, green: 0.27, blue: 0.33), Color(red: 0.10, green: 0.14, blue: 0.18)],
                                     startPoint: .top, endPoint: .bottom))
                .frame(width: 824, height: 824)
            Mascot(isAwake: false).scaleEffect(12.5)
        }
        .frame(width: 1024, height: 1024)
        let image = ImageRenderer(content: art).cgImage!
        let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!
        try png.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
    }
}
