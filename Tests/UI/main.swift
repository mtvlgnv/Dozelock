// Drives the real panel through a script. Made-up accounts, a private clipboard and its own
// keychain item, and it never takes the keyboard, so it is safe to run while you work.
import AppKit
import SwiftUI

setvbuf(stdout, nil, _IONBF, 0)
var failures = 0
func check(_ name: String, _ ok: Bool) {
    print(ok ? "  ok    \(name)" : "  FAIL  \(name)")
    if !ok { failures += 1 }
}
let start = Date()
func mark(_ name: String) { print(String(format: "@%.2f %@", Date().timeIntervalSince(start), name)) }
func wait(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }

/// Real clicks and app switches seen during the run, to explain a surprise if there is one.
var realEvents = 0
let clickCounter = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { _ in realEvents += 1 }
let switchCounter = NSWorkspace.shared.notificationCenter.addObserver(
    forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { _ in realEvents += 1 }

/// A panel that takes no notice of what you are doing on the Mac.
@MainActor func quietController(_ model: Model) -> PanelController {
    let controller = PanelController(model: model)
    controller.takesKeyboard = false
    controller.reactsToOtherApps = false
    return controller
}

@MainActor func press(_ key: UInt16, _ panel: NSPanel) async {
    let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                 windowNumber: panel.windowNumber, context: nil, characters: "", charactersIgnoringModifiers: "",
                                 isARepeat: false, keyCode: key)!
    NSApp.postEvent(event, atStart: false)
    await wait(0.12)
}

@MainActor func cpu(_ seconds: Double) async -> Double {
    let used = clock()
    await wait(seconds)
    return Double(clock() - used) / Double(CLOCKS_PER_SEC) / seconds * 100
}

@MainActor func vault() {
    Vault.service = "com.matveiloginov.latch.test"
    let query = [kSecClass: kSecClassGenericPassword, kSecAttrService: Vault.service] as CFDictionary
    SecItemDelete(query)
    defer { SecItemDelete(query) }
    do {
        check("keychain: empty at first", try Vault.load().isEmpty)
        try Vault.save(Model.samples)
        check("keychain: reads back what was saved", try Vault.load() == Model.samples)
        try Vault.save([Model.samples[1]])
        check("keychain: updates in place", try Vault.load() == [Model.samples[1]])
        let stored = Model(demo: nil)
        stored.rename(stored.accounts[0].id, to: "Renamed")
        check("keychain: an edit survives a restart", Model(demo: nil).accounts.map(\.title) == ["Renamed"])
        let junk = [kSecValueData: Data("not json".utf8)] as CFDictionary
        SecItemUpdate(query, junk)
        let broken = Model(demo: nil)
        broken.delete(UUID())
        var raw: CFTypeRef?
        SecItemCopyMatching([kSecClass: kSecClassGenericPassword, kSecAttrService: Vault.service, kSecReturnData: true] as CFDictionary, &raw)
        check("keychain: unreadable data is reported, never overwritten", broken.notice?.isError == true && raw as? Data == Data("not json".utf8))
    } catch { check("keychain: \(error.localizedDescription)", false) }
}

@MainActor func panel() async {
    let model = Model(demo: Model.samples)
    model.clipboard = NSPasteboard(name: .init("latch.test"))
    let controller = quietController(model)
    let window = controller.panel
    await wait(0.4)
    mark("open"); controller.open(takingKeyboard: false); await wait(0.9)
    check("opens without taking the keyboard", window.isVisible && !window.isKeyWindow)
    let full = PanelController.cardSize.height
    print(String(format: "  info  %.0f%% of one core while open", await cpu(2)))
    mark("search one"); model.query = "git"; await wait(0.7)
    check("typing makes it nod and look down", model.beat?.move == .nod && model.gaze.height == 1)
    check("search finds GitHub", model.selected?.title == "GitHub" && model.matches.count == 1)
    check("card shrinks to fit", PanelController.cardSize.height < full - 200)
    mark("search none"); model.query = "zzz"; await wait(0.7)
    check("no match: puzzled, shakes its head", model.selected == nil && model.mood == .puzzled && model.beat?.move == .shake)
    await press(36, window)
    check("Return with no match copies nothing", model.copied == nil)
    mark("escape"); await press(53, window); await wait(0.5)
    check("Escape clears the search first", model.query.isEmpty && model.isOpen)
    mark("arrows"); await press(125, window); await press(125, window); await press(126, window)
    check("arrow keys move one row each", model.selected?.title == "GitHub")
    for _ in 0..<9 { model.moveSelection(1) }
    await wait(0.4); mark("bottom")
    check("stops at the last row", model.selected?.title == "Amazon Web Services")
    await wait(0.2)

    let calm = Date(timeIntervalSince1970: 1_798_640_020), late = calm.addingTimeInterval(17)
    model.tick(calm); check("calm with 20 s left", model.mood == .calm)
    mark("alarmed"); model.tick(late); check("alarmed with 3 s left", model.mood == .alarmed)
    await wait(0.5)
    model.tick(late.addingTimeInterval(4)); check("relaxes and nods at a new code", model.mood == .calm && model.beat?.move == .nod)
    await wait(0.4)
    model.lastActivity = .distantPast; model.tick(); mark("sleepy"); await wait(1)
    check("dozes off when left alone", model.mood == .sleepy)
    model.stir(); check("wakes at any input", model.mood != .sleepy && model.beat?.move == .perk)
    await wait(0.4)
    mark("poke"); model.poke(); await wait(0.5); check("smiles when poked", model.mood == .happy && model.beat?.move == .poke)
    await wait(1.2)

    model.clipboard.clearContents()
    model.clipboard.setString("otpauth://totp/Vercel:me?secret=GEZDGNBVGY3TQOJQ&issuer=Vercel", forType: .string)
    model.paste(); await wait(0.1)
    check("paste adds an account and selects it", model.accounts.count == 9 && model.selected?.title == "Vercel")
    let added = model.accounts.last!.id
    model.paste()
    check("pasting it again adds nothing", model.accounts.count == 9)
    await wait(0.5)
    check("the new account stays selected", model.selection == added)
    model.query = model.query
    check("rewriting the same search text keeps the selection", model.selection == added)
    mark("rename"); model.renaming = added; await wait(0.5); model.rename(added, to: "  Vercel Pro ")
    check("rename changes only that account", model.accounts.map(\.title) == Model.samples.map(\.title) + ["Vercel Pro"])
    mark("delete"); model.deleting = added; await wait(0.5); model.delete(added)
    check("delete removes only that account", model.accounts == Model.samples)
    await wait(0.4)

    model.moveSelection(2)
    let target = model.accounts[2]
    mark("copy"); let before = target.code(at: .now); await press(36, window); let after = target.code(at: .now)
    let got = model.clipboard.string(forType: .string)
    check("Return copies the current code", got == before || got == after)
    check("hops when a code is copied", model.mood == .happy && model.beat?.move == .hop)
    check("clipboard managers are told to skip it", model.clipboard.types?.contains(.init("org.nspasteboard.ConcealedType")) == true)
    await wait(1.3); mark("closed")
    check("closes by itself after copying", !model.isOpen && !window.isVisible)
    check("menu bar icon smiles after a copy", controller.face?.eyes == .happy)
    await wait(2.2)
    check("then goes back to normal", controller.face?.eyes != .happy)
    let idle = await cpu(4)
    check(String(format: "idle when closed (%.1f%% CPU)", idle), idle < 1)
}

@MainActor func darkWelcome() async {
    NSApp.appearance = NSAppearance(named: .darkAqua)
    let model = Model(demo: [])
    let controller = quietController(model)
    await wait(0.3)
    controller.open(takingKeyboard: false); await wait(0.8); mark("welcome dark")
    await wait(0.4)
    controller.item.button?.performClick(nil); await wait(0.4)
    check("clicking the menu bar icon closes it", !model.isOpen && !controller.panel.isVisible)
    check("shortcut registers", HotKey.register {})
}

/// Opens and closes at awkward moments. Whatever gets cut short, the end state must be right.
@MainActor func interrupt() async {
    let model = Model(demo: Model.samples)
    model.clipboard = NSPasteboard(name: .init("latch.test.interrupt"))
    let controller = quietController(model)
    let window = controller.panel, face = controller.face!
    await wait(0.4)
    var badIcon: [String] = [], badPanel: [String] = [], badRest: [String] = []
    // Milliseconds open before closing, then closed before opening again.
    let pairs = [(0, 0), (0, 40), (30, 90), (60, 10), (90, 120), (120, 150), (150, 170), (180, 185), (200, 200), (220, 240),
                 (250, 300), (280, 360), (300, 430), (100, 520), (50, 600), (400, 130), (500, 175), (120, 250)]
    for (shown, hidden) in pairs {
        let name = "\(shown)/\(hidden)"
        controller.open(takingKeyboard: false); await wait(Double(shown) / 1000)
        controller.close(); await wait(Double(hidden) / 1000)
        controller.open(takingKeyboard: false); await wait(0.45)
        if !face.showsChevron { badIcon.append(name) }
        if !model.isOpen || !window.isVisible || window.alphaValue < 0.99 { badPanel.append(name) }
        controller.close(); await wait(0.8)
        if face.showsChevron || abs(face.squash - 1) > 0.001 || model.isOpen || window.isVisible { badRest.append(name) }
    }
    check("reopening early still shows the chevron \(badIcon)", badIcon.isEmpty)
    check("reopening early still shows the panel \(badPanel)", badPanel.isEmpty)
    check("closing always ends on the resting icon \(badRest)", badRest.isEmpty)
    controller.open(takingKeyboard: false); await wait(0.3)
    model.copy(model.accounts[0]); await wait(0.2)
    controller.close(); await wait(0.25)
    controller.open(takingKeyboard: false); await wait(0.8)
    check("an earlier copy doesn't close a panel you reopened", model.isOpen && window.isVisible)
    controller.close(); await wait(0.3)
}

/// Clicks on the menu bar icon, as the system delivers them.
@MainActor func clicks() async {
    let controller = quietController(Model(demo: Model.samples))
    controller.takesKeyboard = false
    let button = controller.item.button!, window = controller.panel
    await wait(0.5)
    let icon = button.window!.frame
    let center = NSPoint(x: icon.midX, y: icon.midY)
    // Who owns the window that is really on screen where the icon is?
    let top = NSScreen.screens[0].frame.maxY
    for w in CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as! [[String: Any]] {
        let b = w["kCGWindowBounds"] as! [String: Double]
        guard abs(b["X"]! - icon.minX) < 6, abs(b["Y"]! - (top - icon.maxY)) < 12, b["Width"]! < 80, b["Height"]! < 60 else { continue }
        print("  info  icon window owned by \(w["kCGWindowOwnerName"] ?? "?"), ours: \(w["kCGWindowOwnerPID"] as? Int32 == getpid())")
    }
    print("  info  icon frame \(icon)")
    func isShown() -> Bool { window.isVisible && window.alphaValue > 0.99 && controller.face!.showsChevron }
    func isHidden() -> Bool { !window.isVisible && !controller.face!.showsChevron }
    func press() async {
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            NSApp.postEvent(NSEvent.mouseEvent(with: type, location: NSPoint(x: icon.width / 2, y: icon.height / 2), modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: button.window!.windowNumber, context: nil,
                eventNumber: 1, clickCount: 1, pressure: 1)!, atStart: false)
        }
        await wait(0.05)
    }
    await press(); await wait(0.6); check("a click event on the icon opens it", isShown())
    await press(); await wait(0.6); check("a click event on ^ closes it", isHidden())

    controller.open(takingKeyboard: false); await wait(0.6)
    controller.clickedElsewhere(at: center); button.performClick(nil); await wait(0.6)
    check("^ closes it when the click is also seen as outside, first", isHidden())
    if !isHidden() { controller.close(); await wait(0.5) }
    controller.open(takingKeyboard: false); await wait(0.6)
    button.performClick(nil); controller.clickedElsewhere(at: center); await wait(0.6)
    check("^ closes it when the click is also seen as outside, second", isHidden())
    if !isHidden() { controller.close(); await wait(0.5) }
    controller.open(takingKeyboard: false); await wait(0.6)
    controller.clickedElsewhere(at: NSPoint(x: icon.minX - 300, y: 200)); await wait(0.6)
    check("a click outside still closes it", isHidden())
    await wait(0.3)
    button.performClick(nil); await wait(0.6); check("and the icon opens it again after that", isShown())
    controller.clickedElsewhere(at: NSPoint(x: icon.minX - 300, y: 200)); button.performClick(nil); await wait(0.6)
    check("one click never closes and reopens it, wherever it is reported", isHidden())
    for round in 1...4 {
        controller.clickedElsewhere(at: center); button.performClick(nil); await wait(0.35)
        if round.isMultiple(of: 2) ? controller.face!.showsChevron : !controller.face!.showsChevron { check("steady clicking, click \(round)", false) }
    }
    await wait(0.4); check("steady clicking opens and closes in turn", isHidden())
    controller.open(takingKeyboard: false); await wait(0.6)
    controller.close(); await wait(0.4)
}

/// Holds the dark panel still so the search bar can be measured.
@MainActor func still() async {
    NSApp.appearance = NSAppearance(named: .darkAqua)
    let model = Model(demo: Array(Model.samples.prefix(3)))
    let controller = quietController(model)
    await wait(0.4)
    let icon = controller.item.button!.window!.frame
    controller.open(takingKeyboard: false); await wait(1)
    print("bar \(Int(icon.midX) - 152),\(Int(NSScreen.main!.frame.maxY - controller.panel.frame.maxY + 5 + PanelController.cardSize.height) - 50),304,44")
    await wait(1.5)
    model.query = "S"; await wait(1)
    print("typed \(Int(icon.midX) - 152),\(Int(NSScreen.main!.frame.maxY - controller.panel.frame.maxY + 5 + PanelController.cardSize.height) - 50),304,44")
    await wait(1.5)
}

@MainActor func scrollView(in view: NSView) -> NSScrollView? {
    (view as? NSScrollView) ?? view.subviews.lazy.compactMap { scrollView(in: $0) }.first
}

/// The list must start exactly at its top every time the panel opens.
@MainActor func listStart() async {
    var offsets: [Double] = []
    for _ in 0..<5 {
        let model = Model(demo: Model.samples)
        let controller = quietController(model)
        await wait(0.2)
        for reopening in [false, true] {
            controller.open(takingKeyboard: false); await wait(0.9)
            let list = scrollView(in: controller.panel.contentView!)!
            offsets.append(list.contentView.bounds.minY)
            if !reopening { for _ in 0..<7 { model.moveSelection(1) }; await wait(0.5) }
            if !reopening { check("the last row can be reached \(list.contentView.bounds.minY)", list.contentView.bounds.minY > 60) }
            controller.close(); await wait(0.35)
        }
        NSStatusBar.system.removeStatusItem(controller.item)
    }
    check("the list opens at its top \(offsets)", offsets.allSatisfy { abs($0) < 0.5 })
}

/// A plain desktop to photograph the panel on, so nothing of yours ends up in a picture.
/// The menu bar strip shows the app's own live icon.
@MainActor final class Stage {
    let controller: PanelController
    private let window: NSWindow
    private let icon = NSImageView()
    private var mirror: Timer?
    private let clapper = CALayer()
    let region: String

    /// `panelAt` is how far from the left edge the panel hangs. By default it is centered.
    init(_ controller: PanelController, dark: Bool, size: NSSize = NSSize(width: 440, height: 560), panelAt: CGFloat? = nil) {
        self.controller = controller
        NSApp.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        let screen = NSScreen.screens[0].frame, anchor = controller.item.button!.window!.frame
        let bar = screen.maxY - anchor.minY
        let x = min(max(anchor.midX - (panelAt ?? size.width / 2), 0), screen.maxX - size.width)
        window = NSWindow(contentRect: NSRect(x: x, y: screen.maxY - size.height, width: size.width, height: size.height),
                          styleMask: .borderless, backing: .buffered, defer: false)
        window.level = .popUpMenu
        window.ignoresMouseEvents = true
        window.isReleasedWhenClosed = false
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        controller.panel.level = NSWindow.Level(NSWindow.Level.popUpMenu.rawValue + 1)
        let view = NSView(frame: NSRect(origin: .zero, size: size))
        view.wantsLayer = true
        let sky = CAGradientLayer()
        sky.frame = view.bounds
        sky.startPoint = CGPoint(x: 0, y: 1)
        sky.endPoint = CGPoint(x: 1, y: 0)
        sky.colors = (dark ? [0x2B2A4C, 0x1B2B45, 0x3B2440] : [0xFFE3B8, 0xF9C9D3, 0xBFD6F6]).map { (hex: Int) in
            CGColor(red: Double(hex >> 16) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255, alpha: 1)
        }
        view.layer!.addSublayer(sky)
        let strip = CALayer()
        strip.frame = CGRect(x: 0, y: size.height - bar, width: size.width, height: bar)
        strip.backgroundColor = CGColor(gray: dark ? 0 : 1, alpha: 0.28)
        view.layer!.addSublayer(strip)
        icon.frame = NSRect(x: anchor.midX - x - 17, y: size.height - bar, width: 34, height: bar)
        icon.contentTintColor = dark ? .white : .black
        view.addSubview(icon)
        clapper.frame = CGRect(x: 0, y: 0, width: 60, height: 60)
        clapper.backgroundColor = CGColor(red: 1, green: 0, blue: 1, alpha: 1)
        clapper.isHidden = true
        clapper.actions = ["hidden": NSNull()]
        view.layer!.addSublayer(clapper)
        window.contentView = view
        region = "\(Int(x)),0,\(Int(size.width)),\(Int(size.height))"
        window.orderFrontRegardless()
        mirror = Timer(timeInterval: 1 / 60, repeats: true) { [icon, weak controller] _ in
            MainActor.assumeIsolated { icon.image = controller?.item.button?.image }
        }
        RunLoop.main.add(mirror!, forMode: .common)
    }

    func clap(_ on: Bool) { clapper.isHidden = !on }

    func strike() { mirror?.invalidate(); window.orderOut(nil) }
}

/// Codes fresh enough that the countdown doesn't run out in the picture.
@MainActor func freshCodes(atLeast seconds: Double) async {
    let left = 30 - Date.now.timeIntervalSince1970.truncatingRemainder(dividingBy: 30)
    if left < seconds { await wait(left + 0.3) }
}

/// The pictures in docs/. Tools/shots.sh takes one each time a line appears.
@MainActor func shots() async {
    for (name, dark, accounts) in [("light", false, Model.samples), ("dark", true, Model.samples), ("welcome", false, [])] {
        let model = Model(demo: accounts)
        let controller = quietController(model)
        await wait(0.3)
        let stage = Stage(controller, dark: dark)
        await freshCodes(atLeast: 10)
        controller.open(takingKeyboard: false)
        await wait(1.6)
        print("shot \(name) \(stage.region)")
        await wait(1.2)
        controller.close(); await wait(0.3)
        stage.strike()
        NSStatusBar.system.removeStatusItem(controller.item)
    }
}

/// Stands in for the mouse, so a film never depends on yours.
@MainActor final class StandInPointer {
    private let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 48, height: 48), styleMask: .borderless, backing: .buffered, defer: false)
    private let arrow = NSImageView()
    private(set) var at: NSPoint
    var moved: () -> Void = {}

    init(at start: NSPoint) {
        at = start
        window.isOpaque = false
        window.backgroundColor = .clear
        window.ignoresMouseEvents = true
        window.isReleasedWhenClosed = false
        window.level = NSWindow.Level(NSWindow.Level.popUpMenu.rawValue + 2)
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        arrow.image = NSCursor.arrow.image
        arrow.imageScaling = .scaleProportionallyUpOrDown
        window.contentView!.addSubview(arrow)
        size(1)
        place()
    }

    private func place() {
        let spot = NSCursor.arrow.hotSpot
        window.setFrameOrigin(NSPoint(x: at.x - 6 - spot.x, y: at.y - 42 + spot.y))
    }

    private func size(_ scale: CGFloat) {
        let image = NSCursor.arrow.image.size
        arrow.frame = NSRect(x: 6, y: 42 - image.height * scale, width: image.width * scale, height: image.height * scale)
    }

    func show(_ on: Bool) { on ? window.orderFrontRegardless() : window.orderOut(nil) }

    func glide(_ seconds: Double, along path: (Double) -> NSPoint) async {
        let start = CACurrentMediaTime()
        while true {
            let t = min((CACurrentMediaTime() - start) / seconds, 1)
            at = path(t * t * (3 - 2 * t))
            place()
            moved()
            if t == 1 { return }
            await wait(0.008)
        }
    }

    func glide(to end: NSPoint, _ seconds: Double) async {
        let start = at
        await glide(seconds) { t in
            // A slight arc, the way a hand moves.
            NSPoint(x: start.x + (end.x - start.x) * t + 18 * sin(.pi * t), y: start.y + (end.y - start.y) * t)
        }
    }

    func press() async { size(0.82); await wait(0.09); size(1) }
}

/// One take of everything worth showing. Tools/film.sh records it and Tools/edit.py cuts it.
@MainActor func demoFilm() async {
    let model = Model(demo: Model.samples)
    model.clipboard = NSPasteboard(name: .init("latch.test"))
    let controller = quietController(model)
    controller.panel.ignoresMouseEvents = true
    await wait(0.4)
    let icon = controller.item.button!.window!.frame
    let stage = Stage(controller, dark: false, size: NSSize(width: 960, height: 540), panelAt: 640)
    controller.iconFrame = icon
    let pointer = StandInPointer(at: NSPoint(x: icon.midX - 150, y: icon.midY - 300))
    controller.pointer = { pointer.at }
    pointer.moved = { if model.isOpen { controller.followPointer() } }
    print("region \(stage.region)")
    await wait(2)
    // The clapper: one bright flash ties the times below to the film.
    let start = CACurrentMediaTime()
    stage.clap(true); await wait(0.15); stage.clap(false)
    func at(_ time: Double, _ name: String) async {
        await wait(max(0, start + time - CACurrentMediaTime()))
        print(String(format: "mark %@ %.3f", name, CACurrentMediaTime() - start))
    }
    // Whole seconds, so the countdown still ticks on time: 20 left when the panel opens at 3.
    let left = 30 - (Date.now.timeIntervalSince1970 + 2.85).truncatingRemainder(dividingBy: 30)
    let shift = (left - 20).rounded()
    model.clock = { .now + shift }

    await at(0.6, "title")
    await at(2.0, "reach"); pointer.show(true)
    await pointer.glide(to: NSPoint(x: icon.midX + 2, y: icon.midY - 3), 0.85)
    await at(3.0, "open"); async let press: Void = pointer.press(); controller.open(takingKeyboard: false); await press
    await at(4.6, "eyes")
    let eyes = NSPoint(x: controller.panel.frame.midX, y: controller.panel.frame.maxY - 50)
    await pointer.glide(to: NSPoint(x: eyes.x + 95, y: eyes.y - 10), 0.45)
    await pointer.glide(1.9) { t in
        NSPoint(x: eyes.x + 95 * cos(-2 * .pi * t), y: eyes.y - 10 + 62 * sin(-2 * .pi * t) * (sin(-2 * .pi * t) > 0 ? 0.35 : 1))
    }
    await pointer.glide(to: NSPoint(x: eyes.x - 230, y: eyes.y - 330), 0.5); pointer.show(false)
    await at(8.0, "search")
    for text in ["g", "gi", "git"] { model.query = text; await wait(0.2) }
    await at(9.9, "copy"); model.copy(model.selected!)
    await at(12.9, "again"); controller.open(takingKeyboard: false)
    await at(14.6, "typo")
    for text in ["g", "go", "goo", "goog", "googz"] { model.query = text; await wait(0.15) }
    await at(16.6, "clear"); model.query = ""
    await at(18.0, "nervous")
    await at(24.4, "doze"); model.lastActivity = .distantPast
    await at(28.5, "end")
    // Stay up until the camera is certainly off, so it never sees what is behind the backdrop.
    await wait(7)
    stage.strike()
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
Task { @MainActor in
    if CommandLine.arguments.contains("--list") {
        await listStart()
        print(failures == 0 ? "All passed" : "\(failures) FAILED")
        exit(failures == 0 ? 0 : 1)
    }
    if CommandLine.arguments.contains("--shots") {
        await shots()
        exit(0)
    }
    if CommandLine.arguments.contains("--demo-film") {
        await demoFilm()
        exit(0)
    }
    if CommandLine.arguments.contains("--clicks") {
        await clicks()
        print("  info  \(realEvents) real clicks or app switches meanwhile")
        print(failures == 0 ? "All passed" : "\(failures) FAILED")
        exit(failures == 0 ? 0 : 1)
    }
    if CommandLine.arguments.contains("--still") {
        await still()
        exit(0)
    }
    if CommandLine.arguments.contains("--interrupt") {
        await interrupt()
        print("  info  \(realEvents) real clicks or app switches meanwhile")
        print(failures == 0 ? "All passed" : "\(failures) FAILED")
        exit(failures == 0 ? 0 : 1)
    }
    vault()
    await panel()
    await darkWelcome()
    print("  info  \(realEvents) real clicks or app switches meanwhile")
    print(failures == 0 ? "All passed" : "\(failures) FAILED")
    exit(failures == 0 ? 0 : 1)
}
app.run()
