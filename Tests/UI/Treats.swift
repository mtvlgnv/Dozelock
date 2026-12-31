// The lucky-code party and dragging a code out of the list.
import AppKit
import SwiftUI

/// At this moment these made-up keys give 777777, 012345 and 481481.
let luckyMoment = Date(timeIntervalSince1970: 1_798_640_010)
let luckyAccounts = [("Figma", "lucky 349434"), ("GitHub", "lucky 658838"), ("Notion", "lucky 1151588")].map {
    Account(issuer: $0.0, name: "alex@example.com", secret: Data($0.1.utf8))
}

@MainActor func luckyModel(_ lucky: [Account]) -> Model {
    var accounts = Model.samples.filter { sample in !lucky.contains { $0.issuer == sample.issuer } }
    accounts.insert(contentsOf: lucky, at: 1)
    let model = Model(demo: accounts)
    model.clipboard = NSPasteboard(name: .init("dozelock.test.treats"))
    return model
}

/// Moves the model's clock, in whole seconds so that it still ticks on time. The next tick is `seconds` after the moment.
@MainActor func jump(_ model: Model, to seconds: Double) {
    let shift = (luckyMoment.timeIntervalSinceNow + seconds).rounded()
    model.clock = { .now + shift }
}

@MainActor func treats() async {
    let model = luckyModel([luckyAccounts[0]])
    let doorman = FakeDoorman(); model.doorman = doorman
    let controller = quietController(model), window = controller.panel
    check("the test key is lucky at the chosen moment", luckyAccounts.map { $0.code(at: luckyMoment) } == ["777777", "012345", "481481"])
    await wait(0.3)
    jump(model, to: -3); controller.open(takingKeyboard: false); await wait(1.4)
    check("no party for ordinary codes", !model.isPartying && model.beat?.move != .party)
    await wait(3)
    check("a party when a lucky code comes up", model.isPartying && model.mood == .party && model.beat?.move == .party)
    let parties = model.beat?.count
    await wait(3.2)
    check("it ends by itself", !model.isPartying && model.mood == .calm)
    await wait(2)
    check("one party for each code", !model.isPartying && model.beat?.count == parties)
    controller.close(); await wait(0.4)
    controller.open(takingKeyboard: false); await wait(2)
    check("coming back doesn't repeat it", !model.isPartying)
    controller.close(); await wait(0.4)

    // Each of these gets a panel of its own, so its code hasn't had its party yet.
    func fresh(_ seconds: Double) async -> (Model, PanelController) {
        let model = luckyModel([luckyAccounts[0]]); model.doorman = doorman
        let controller = quietController(model)
        await wait(0.2)
        jump(model, to: seconds); controller.open(takingKeyboard: false)
        return (model, controller)
    }
    func put(away controller: PanelController) async { controller.close(); await wait(0.4); NSStatusBar.system.removeStatusItem(controller.item) }

    let (searching, searchingPanel) = await fresh(-3), (dozing, dozingPanel) = await fresh(-3)
    let (late, latePanel) = await fresh(24), (opened, openedPanel) = await fresh(5)
    searching.query = "stripe"; dozing.lastActivity = .distantPast
    await wait(2)
    check("a party for one that is already there on opening", opened.isPartying)
    opened.copy(opened.accounts[1]); await wait(0.1)
    check("copying comes first", opened.mood == .happy && opened.clipboard.string(forType: .string) == "777777")
    check("dozing until it comes up", dozing.mood == .sleepy)
    await wait(2)
    check("none for a code the search has hidden", !searching.isPartying)
    let left = dozing.lastActivity
    check("it even wakes a sleeping padlock", dozing.mood == .party)
    check("but that doesn't count as you being there", left == .distantPast && dozing.isDrowsy)
    dozingPanel.close(); await wait(0.5)
    check("closing ends the party", !dozing.isPartying)
    check("none in the last seconds", !late.isPartying)
    for panel in [openedPanel, searchingPanel, dozingPanel, latePanel] { await put(away: panel) }

    let (locked, lockedPanel) = await fresh(-20)
    locked.setLock(true); await wait(0.5); locked.screen = .locked
    jump(locked, to: -1); await wait(3)
    check("none while locked", locked.screen == .locked && !locked.isPartying)
    await put(away: lockedPanel)
    check("panel gone", !window.isVisible)

    // Dragging, without a mouse: the model's side of it. --drag lets a real one through.
    let (model2, controller2) = await fresh(-20)
    let stripe = model2.accounts[3]
    model2.clipboard.clearContents(); model2.clipboard.setString("mine", forType: .string)
    await wait(0.8)
    model2.drag(stripe, .initial); model2.drag(stripe, .active)
    check("dragging selects the code and keeps the panel open", model2.isDragging && model2.selection == stripe.id && model2.isBusy)
    controller2.clickedElsewhere(at: NSPoint(x: 5, y: 5)); await wait(0.3)
    check("even over other apps", model2.isOpen)
    model2.drag(stripe, .ended(.cancel)); await wait(1.2)
    check("letting go nowhere changes nothing", model2.isOpen && !model2.isDragging && model2.copied == nil)
    model2.drag(stripe, .initial); model2.drag(stripe, .ended(.copy)); await wait(0.2)
    check("a drop is celebrated like a copy", model2.copied == stripe.id && model2.wasDropped && model2.mood == .happy)
    await wait(1.2)
    check("and closes the panel", !model2.isOpen)
    check("the clipboard keeps what was on it", model2.clipboard.string(forType: .string) == "mine")
    NSStatusBar.system.removeStatusItem(controller2.item)
}

/// A party in front of a plain backdrop, to look at. Prints the region and when the code comes up.
@MainActor func partyFilm(dark: Bool) async {
    let model = luckyModel([luckyAccounts[0]]), controller = quietController(model)
    controller.panel.ignoresMouseEvents = true
    await wait(0.4)
    let stage = Stage(controller, dark: dark)
    print("region \(stage.region)")
    await wait(2)
    let start = Date.now
    jump(model, to: -4); controller.open(takingKeyboard: false)
    print(String(format: "party %.2f", luckyMoment.timeIntervalSince(model.clock()) + Date.now.timeIntervalSince(start)))
    await wait(9.5)
    controller.close(); await wait(3)
    stage.strike()
}

/// Stands in for the drag macOS would run. A real one follows the real mouse, and yours is busy.
final class CaughtDrag: NSDraggingSession {
    static var latest: CaughtDrag?
    var board = NSPasteboard(name: .init("dozelock.test.drag"))
    var source: NSDraggingSource?
    override var draggingPasteboard: NSPasteboard { board }
    override var draggingSequenceNumber: Int { 7 }
    override var draggingLocation: NSPoint { .zero }
    override var draggingFormation: NSDraggingFormation { get { .none } set {} }
    override var animatesToStartingPositionsOnCancelOrFail: Bool { get { false } set {} }

    /// From now on nothing is really dragged. What would have been is kept here.
    static func setTrap() {
        let block: @convention(block) (AnyObject, NSArray, AnyObject, AnyObject) -> NSDraggingSession = { _, items, _, source in
            let drag = CaughtDrag()
            drag.source = source as? NSDraggingSource
            drag.board.clearContents()
            drag.board.writeObjects((items as! [NSDraggingItem]).compactMap { $0.item as? NSPasteboardWriting })
            latest = drag
            drag.source?.draggingSession?(drag, willBeginAt: .zero)
            return drag
        }
        for (owner, name): (AnyClass, String) in [(NSView.self, "event"), (NSView.self, "gesture"), (NSWindow.self, "event")] {
            let begin = class_getInstanceMethod(owner, Selector(("beginDraggingSessionWithItems:\(name):source:")))!
            method_setImplementation(begin, imp_implementationWithBlock(block))
        }
    }

    func end(_ operation: NSDragOperation) { source?.draggingSession?(self, endedAt: .zero, operation: operation) }
}

/// Mouse events on the list, the way the system delivers them.
@MainActor func dragging() async {
    CaughtDrag.setTrap()
    let model = luckyModel([]), controller = quietController(model), window = controller.panel
    model.clipboard.clearContents(); model.clipboard.setString("mine", forType: .string)
    await wait(0.3)
    func mouse(_ type: NSEvent.EventType, _ x: CGFloat, _ y: CGFloat) async {
        NSApp.postEvent(NSEvent.mouseEvent(with: type, location: NSPoint(x: x, y: y), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1)!, atStart: false)
        await wait(0.03)
    }
    let x = Metrics.window.width / 2, second = Metrics.window.height - Metrics.topGap - 91 - Metrics.row * 1.5
    func pull() async {
        CaughtDrag.latest = nil
        await mouse(.leftMouseDown, x, second)
        await wait(0.1)
        for step in 1...8 { await mouse(.leftMouseDragged, x - CGFloat(step) * 5, second - CGFloat(step) * 3) }
        await wait(0.2)
    }
    await freshCodes(atLeast: 12)
    controller.open(takingKeyboard: false); await wait(1)
    let account = model.accounts[1]
    await pull()
    check("pulling a row starts a drag", CaughtDrag.latest != nil)
    check("it carries the code, without the gap", CaughtDrag.latest?.board.string(forType: .string) == account.code(at: .now))
    print("  info  carried as \(CaughtDrag.latest?.board.types?.map(\.rawValue) ?? [])")
    check("the panel knows", model.isDragging && model.selection == account.id)
    CaughtDrag.latest?.end([]); await mouse(.leftMouseUp, x, second); await wait(0.4)
    check("dropped nowhere: the panel stays, nothing is copied", model.isOpen && !model.isDragging && model.copied == nil)
    await pull()
    CaughtDrag.latest?.end(.copy); await mouse(.leftMouseUp, x, second); await wait(0.3)
    check("dropped into a text field: the padlock hops", model.copied == account.id && model.wasDropped)
    await wait(1.1)
    check("and the panel closes", !model.isOpen)
    check("the clipboard was never touched", model.clipboard.string(forType: .string) == "mine")
    await freshCodes(atLeast: 5)
    controller.open(takingKeyboard: false); await wait(1)
    await mouse(.leftMouseDown, x, second); await mouse(.leftMouseUp, x, second); await wait(0.3)
    check("a plain click still copies", model.copied == account.id && !model.wasDropped && model.clipboard.string(forType: .string) == account.code(at: .now))
    controller.close(); await wait(0.4)
}
