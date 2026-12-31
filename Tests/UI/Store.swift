import AppKit
import SwiftUI

/// One App Store picture: the real panel at a larger size, next to a line of text.
private struct Poster: View {
    var model: Model
    var title: String, line: String, dark: Bool

    var body: some View {
        let sky: [Color] = dark ? [Color(red: 0.17, green: 0.165, blue: 0.30), Color(red: 0.105, green: 0.17, blue: 0.27), Color(red: 0.23, green: 0.14, blue: 0.25)]
            : [Color(red: 1, green: 0.89, blue: 0.72), Color(red: 0.98, green: 0.79, blue: 0.83), Color(red: 0.75, green: 0.84, blue: 0.965)]
        ZStack(alignment: .topLeading) {
            LinearGradient(colors: sky, startPoint: .topLeading, endPoint: .bottomTrailing)
            Color(white: dark ? 0 : 1).opacity(0.28).frame(height: 40)
            Image(systemName: "chevron.up").font(.system(size: 17, weight: .bold)).frame(width: 60, height: 40).offset(x: 1025 - 30)
            VStack(alignment: .leading, spacing: 22) {
                Text(title).font(.system(size: 76, weight: .bold, design: .rounded)).lineSpacing(-4)
                Text(line).font(.system(size: 29, weight: .medium, design: .rounded)).foregroundStyle(.secondary).lineSpacing(5)
            }
            .frame(width: 580, height: 860, alignment: .leading)
            .offset(x: 96, y: 24)
            PanelRoot(model: model, origin: 0.5)
                .scaleEffect(1.68, anchor: .top)
                .offset(x: 1025 - Metrics.window.width / 2, y: 40)
        }
        .foregroundStyle(dark ? .white : Color(red: 0.13, green: 0.10, blue: 0.16))
        .frame(width: 1440, height: 900)
        .clipped()
        .environment(\.colorScheme, dark ? .dark : .light)
    }
}

/// Services that don't exist, so no picture shows anyone else's name.
@MainActor private func madeUp() -> Model {
    let model = Model(demo: [("Paperkite", "sam@example.com"), ("Tidepool Cloud", "sam@example.com"), ("Fernhill", "sam-dev"), ("Mossy Mail", "sam@example.com"),
                             ("Moonpost", "team@example.com"), ("Biscuit Social", "@sam"), ("Owl & Oak", "sam@example.com"), ("Comet Notes", "sam@example.com")]
        .map { Account(issuer: $0.0, name: $0.1, secret: Data("store \($0.0)".utf8)) })
    model.clipboard = NSPasteboard(name: .init("dozelock.test"))
    func draw(_ row: Int, _ back: NSColor, _ paint: @escaping () -> Void) {
        let image = NSImage(size: NSSize(width: 128, height: 128), flipped: false) { box in back.setFill(); box.fill(); paint(); return true }
        model.setPicture(Picture(shrinking: image), for: model.accounts[row].id)
    }
    draw(0, NSColor(srgbRed: 0.33, green: 0.62, blue: 0.95, alpha: 1)) {
        let kite = NSBezierPath(); kite.move(to: NSPoint(x: 70, y: 106)); kite.line(to: NSPoint(x: 100, y: 72)); kite.line(to: NSPoint(x: 62, y: 30)); kite.line(to: NSPoint(x: 38, y: 78)); kite.close()
        NSColor.white.setFill(); kite.fill()
        let cross = NSBezierPath(); cross.lineWidth = 4; cross.move(to: NSPoint(x: 70, y: 106)); cross.line(to: NSPoint(x: 62, y: 30)); cross.move(to: NSPoint(x: 38, y: 78)); cross.line(to: NSPoint(x: 100, y: 72))
        NSColor(srgbRed: 0.33, green: 0.62, blue: 0.95, alpha: 1).setStroke(); cross.stroke()
    }
    draw(2, NSColor(srgbRed: 1, green: 0.80, blue: 0.42, alpha: 1)) {
        NSColor(srgbRed: 1, green: 0.95, blue: 0.80, alpha: 1).setFill(); NSBezierPath(ovalIn: NSRect(x: 66, y: 62, width: 34, height: 34)).fill()
        NSColor(srgbRed: 0.30, green: 0.62, blue: 0.42, alpha: 1).setFill(); NSBezierPath(ovalIn: NSRect(x: -30, y: -60, width: 124, height: 124)).fill()
        NSColor(srgbRed: 0.20, green: 0.48, blue: 0.34, alpha: 1).setFill(); NSBezierPath(ovalIn: NSRect(x: 44, y: -76, width: 124, height: 124)).fill()
    }
    draw(4, NSColor(srgbRed: 0.22, green: 0.20, blue: 0.45, alpha: 1)) {
        NSColor(srgbRed: 1, green: 0.93, blue: 0.70, alpha: 1).setFill(); NSBezierPath(ovalIn: NSRect(x: 34, y: 30, width: 66, height: 66)).fill()
        NSColor(srgbRed: 0.22, green: 0.20, blue: 0.45, alpha: 1).setFill(); NSBezierPath(ovalIn: NSRect(x: 54, y: 44, width: 62, height: 62)).fill()
    }
    return model
}

/// The App Store pictures. Tools/store-shots.sh takes one each time a line appears.
@MainActor func storePictures() async {
    let window = NSWindow(contentRect: NSRect(x: 0, y: NSScreen.screens[0].frame.maxY - 900, width: 1440, height: 900), styleMask: .borderless, backing: .buffered, defer: false)
    window.level = .popUpMenu
    window.ignoresMouseEvents = true
    window.isReleasedWhenClosed = false
    window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
    func scene(_ title: String, _ line: String, dark: Bool = false) async -> Model {
        let model = madeUp()
        NSApp.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.contentView = NSHostingView(rootView: Poster(model: model, title: title, line: line, dark: dark))
        window.orderFrontRegardless()
        await freshCodes(atLeast: 11)
        model.willOpen(midway: false); await wait(0.1)
        // Nothing is being typed in here, and text sits lower then. Renaming nothing evens that out.
        model.renaming = UUID()
        model.isOpen = true; model.arrived = true; await wait(1.6)
        return model
    }
    func shot(_ name: String) async {
        // Between two ticks, so the countdown isn't changing.
        await wait((1.35 - Date.now.timeIntervalSince1970.truncatingRemainder(dividingBy: 1)).truncatingRemainder(dividingBy: 1))
        print("shot \(name) \(window.windowNumber)"); await wait(1.2)
    }
    var model = await scene("Your codes,\none click away", "Every two-factor code you need,\nright in the menu bar.")
    await shot("1-open"); model.isOpen = false; model.didClose()
    model = await scene("Type to\nfind a code", "A couple of letters is enough.")
    model.query = "mo"; await wait(0.9); await shot("2-search"); model.isOpen = false; model.didClose()
    model = await scene("Return\ncopies it", "The clipboard is cleared\na minute later.")
    // The sparks last half a second and the camera takes a moment, so try a few times. Tools/store.py uses one.
    for take in 0..<8 {
        model.copy(model.accounts[0]); await wait(0.06 + Double(take) * 0.04)
        print("shot 3-copied-\(take) \(window.windowNumber)"); await wait(1.1)
        withAnimation { model.copied = nil }; await wait(0.6)
    }
    model.copy(model.accounts[0]); await wait(1.2)
    print("shot 3-ticked \(window.windowNumber)"); await wait(0.6)
    model.isOpen = false; model.didClose()
    model = await scene("Bring your\ncodes over", "Scan the export QR code\non your phone. That’s it.")
    model.screen = .scanning; await wait(0.9); await shot("4-scan"); model.isOpen = false; model.didClose()
    model = await scene("No account.\nNo network.", "Codes stay in your Mac’s keychain.\nThe padlock naps when you’re away.", dark: true)
    model.lastActivity = .distantPast; await wait(2.6); await shot("5-nap")
    window.orderOut(nil)
}
