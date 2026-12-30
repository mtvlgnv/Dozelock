import AppKit
import Carbon.HIToolbox
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var controller: PanelController!

    func applicationDidFinishLaunching(_: Notification) {
        let demo = CommandLine.arguments.contains("--demo")
        if !demo, let first = Self.earlierCopy() { return Self.handOver(to: first) }
        NSApp.mainMenu = Self.editMenu()
        controller = PanelController(model: Model(demo: demo ? Model.samples : nil))
        controller.model.useShortcut = { [controller] shortcut in
            guard let shortcut else { HotKey.pause(); return true }
            return HotKey.register(shortcut) { controller?.toggle() }
        }
        _ = controller.model.useShortcut(controller.model.shortcut)
        let lock: @Sendable (Notification) -> Void = { [controller] _ in MainActor.assumeIsolated { controller?.model.lockNow() } }
        DistributedNotificationCenter.default().addObserver(forName: .init("com.apple.screenIsLocked"), object: nil, queue: .main, using: lock)
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main, using: lock)
        controller.openAtLaunch(always: demo)
    }

    func applicationShouldHandleReopen(_: NSApplication, hasVisibleWindows _: Bool) -> Bool {
        controller?.open()
        return false
    }

    /// Another copy of the app that was already running, say one in Applications and this one on the Desktop.
    private static func earlierCopy() -> NSRunningApplication? {
        let me = NSRunningApplication.current
        guard let id = Bundle.main.bundleIdentifier, let mine = me.launchDate else { return nil }
        return NSRunningApplication.runningApplications(withBundleIdentifier: id).first {
            guard $0 != me, !$0.isTerminated, let theirs = $0.launchDate else { return false }
            return (theirs, $0.processIdentifier) < (mine, me.processIdentifier)
        }
    }

    /// Opens that copy's panel and quits, so there is never a second padlock.
    private static func handOver(to first: NSRunningApplication) {
        guard let url = first.bundleURL else { return NSApp.terminate(nil) }
        NSWorkspace.shared.openApplication(at: url, configuration: .init()) { _, _ in
            DispatchQueue.main.async { NSApp.terminate(nil) }
        }
    }

    /// Never visible, but text fields need it for ⌘C, ⌘V, ⌘A and ⌘Z.
    private static func editMenu() -> NSMenu {
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        let main = NSMenu()
        main.addItem(NSMenuItem())
        let item = NSMenuItem()
        item.submenu = edit
        main.addItem(item)
        return main
    }
}

private final class KeyPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

@MainActor
final class PanelController {
    /// Reported by the card, used to tell clicks on it from clicks beside it.
    static var cardSize = CGSize.zero

    let model: Model
    let item = NSStatusBar.system.statusItem(withLength: 34)
    let panel: NSPanel
    private let host: NSHostingView<PanelRoot>
    private var monitors: [Any] = []
    private(set) var face: MenuBarFace?
    /// What was asked for last. The animations catch up with it.
    private var wantsOpen = false
    private var closedFromOutside: TimeInterval = 0
    /// Counts every open and close, so work left over from an earlier one can tell it is out of date.
    private var turn = 0

    init(model: Model) {
        self.model = model
        host = NSHostingView(rootView: PanelRoot(model: model, origin: 0.5))
        host.sizingOptions = []
        panel = KeyPanel(contentRect: NSRect(origin: .zero, size: Metrics.window),
                         styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        panel.acceptsMouseMovedEvents = true
        panel.title = "Dozelock"
        panel.contentView = host

        model.closePanel = { [weak self] in self?.close() }
        model.takeKeyboard = { [weak self] in
            guard let self, takesKeyboard, wantsOpen else { return }
            panel.makeKeyAndOrderFront(nil)
        }
        item.autosaveName = "Dozelock"
        if let button = item.button {
            face = MenuBarFace(button: button)
            button.target = self
            button.action = #selector(clicked)
            button.sendAction(on: [.leftMouseDown, .rightMouseDown])
            button.setAccessibilityLabel("Dozelock")
            button.toolTip = "Dozelock"
        }
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            guard app != .current else { return }
            MainActor.assumeIsolated {
                guard let self, self.reactsToOtherApps else { return }
                self.closeUnlessBusy()
            }
        }
    }

    @objc private func clicked() {
        // Still the same click that has just closed it from outside, so it isn't asking to open.
        if !wantsOpen, ProcessInfo.processInfo.systemUptime - closedFromOutside < 0.3 { return }
        toggle()
    }

    func toggle() { wantsOpen ? close() : open(takingKeyboard: takesKeyboard) }

    /// Tests turn this off so they never catch what you are typing.
    var takesKeyboard = true
    /// Tests turn this off so that using your Mac meanwhile can't close their panel.
    var reactsToOtherApps = true
    /// Films pin the panel here, since other menu bar icons can come and go meanwhile.
    var iconFrame: NSRect?
    /// Films use a stand-in pointer.
    var pointer: () -> NSPoint = { NSEvent.mouseLocation }

    /// First run: show where the app lives instead of starting silently.
    func openAtLaunch(always: Bool) {
        guard always || model.accounts.isEmpty else { return }
        Task {
            try? await Task.sleep(for: .milliseconds(500))
            // Nobody asked for the panel at this moment, so leave the keyboard with whatever is in use.
            open(takingKeyboard: false)
        }
    }

    func open(takingKeyboard: Bool = true) {
        guard !wantsOpen else { return }
        wantsOpen = true
        turn += 1
        // Still folding away from last time? Then turn it around from wherever it is.
        let midway = panel.isVisible
        model.willOpen(midway: midway)
        if !midway {
            place()
            panel.alphaValue = 0
        }
        takingKeyboard ? panel.makeKeyAndOrderFront(nil) : panel.orderFrontRegardless()
        watch()
        face?.panelOpened()
        // Let the first frame lay out before it moves, so the spring starts clean.
        DispatchQueue.main.async { [self, turn] in
            guard turn == self.turn else { return }
            model.isOpen = true
            model.arrived = true
            model.play(midway ? .perk : .arrive)
            NSAnimationContext.runAnimationGroup { $0.duration = 0.14; panel.animator().alphaValue = 1 }
            // After the click has finished, or AppKit clears it again.
            item.button?.highlight(true)
        }
        if model.screen == .locked {
            Task { [turn] in
                // Let the panel land first, so it's clear what is being unlocked.
                try? await Task.sleep(for: .milliseconds(450))
                if turn == self.turn { model.unlock() }
            }
        }
    }

    func close() {
        guard wantsOpen else { return }
        wantsOpen = false
        turn += 1
        unwatch()
        model.isOpen = false
        face?.panelClosed(afterCopy: model.copied != nil)
        DispatchQueue.main.async { [self] in item.button?.highlight(wantsOpen) }
        NSAnimationContext.runAnimationGroup {
            $0.duration = 0.18
            panel.animator().alphaValue = 0
        } completionHandler: { [self, turn] in
            MainActor.assumeIsolated {
                guard turn == self.turn else { return }
                panel.orderOut(nil)
                model.didClose()
            }
        }
    }

    /// The system can report a click on our own menu bar icon here too, just before the icon's
    /// action runs. Closing now would make that action open the panel again.
    func clickedElsewhere(at point: NSPoint) {
        if let icon = item.button?.window?.frame, icon.insetBy(dx: -2, dy: -6).contains(point) { return }
        closeUnlessBusy()
    }

    private func closeUnlessBusy() {
        guard wantsOpen, !model.isBusy else { return }
        closedFromOutside = ProcessInfo.processInfo.systemUptime
        close()
    }

    private func place() {
        guard let anchor = item.button?.window, let screen = anchor.screen ?? NSScreen.main else { return }
        let icon = iconFrame ?? anchor.frame
        let half = Metrics.width / 2
        let area = screen.visibleFrame
        let x = min(max(icon.midX, area.minX + half + 8), area.maxX - half - 8)
        let top = min(icon.minY, screen.frame.maxY)
        panel.setFrame(NSRect(x: x - Metrics.window.width / 2, y: top - Metrics.window.height,
                              width: Metrics.window.width, height: Metrics.window.height), display: false)
        host.rootView = PanelRoot(model: model, origin: (icon.midX - (x - half)) / Metrics.width)
    }

    // MARK: Mouse and keyboard

    private func watch() {
        unwatch()
        let clicksElsewhere = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.reactsToOtherApps else { return }
                self.clickedElsewhere(at: NSEvent.mouseLocation)
            }
        }
        let movesElsewhere = NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.reactsToOtherApps else { return }
                self.followPointer()
            }
        }
        let own = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDown, .keyDown, .flagsChanged]) { [weak self] event in
            guard let self else { return event }
            // AppKit always calls this on the main thread. nil means "used up", so it must reach AppKit as nil.
            nonisolated(unsafe) var result: NSEvent? = event
            nonisolated(unsafe) let incoming = event
            MainActor.assumeIsolated { result = self.handle(incoming) }
            return result
        }
        monitors = [clicksElsewhere, movesElsewhere, own].compactMap { $0 }
        followPointer()
    }

    private func unwatch() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
    }

    func followPointer() {
        model.stir()
        let pointer = pointer()
        let eyes = NSPoint(x: panel.frame.midX, y: panel.frame.maxY - Metrics.topGap - 45)
        let dx = pointer.x - eyes.x, dy = eyes.y - pointer.y
        let distance = max(hypot(dx, dy), 1)
        let reach = min(distance / 130, 1)
        let next = CGSize(width: dx / distance * reach, height: dy / distance * reach)
        guard hypot(next.width - model.gaze.width, next.height - model.gaze.height) > 0.03 else { return }
        withAnimation(.spring(duration: 0.3, bounce: 0.1)) { model.gaze = next }
    }

    /// Returns nil when the event was used up here.
    private func handle(_ event: NSEvent) -> NSEvent? {
        guard event.window === panel else { return event }
        switch event.type {
        case .mouseMoved:
            followPointer()
            return event
        case .leftMouseDown:
            let card = NSRect(x: Metrics.margin, y: Metrics.window.height - Metrics.topGap - Self.cardSize.height,
                              width: Self.cardSize.width, height: Self.cardSize.height)
            if card.contains(event.locationInWindow) { return event }
            closeUnlessBusy()
            return nil
        case .keyDown:
            return key(event)
        case .flagsChanged where model.screen == .shortcut:
            model.hold(Shortcut.carbon(event.modifierFlags))
            return event
        default:
            return event
        }
    }

    private func key(_ event: NSEvent) -> NSEvent? {
        // Let Chinese, Japanese and Korean input finish composing first.
        if let editor = panel.firstResponder as? NSTextView, editor.hasMarkedText() { return event }
        let command = event.modifierFlags.contains(.command)
        if model.screen == .shortcut {
            let new = Shortcut(event)
            new.modifiers == 0 && Int(event.keyCode) == kVK_Escape ? model.goBack() : model.use(new)
            return nil
        }
        switch Int(event.keyCode) {
        case kVK_Escape:
            if model.renaming != nil {
                model.renaming = nil
            } else if model.deleting != nil {
                withAnimation(.snappy) { model.deleting = nil }
            } else if model.screen == .scanning {
                model.finishScanning()
            } else if [.backup, .restore].contains(model.screen) {
                model.goBack()
            } else if !model.query.isEmpty {
                model.query = ""
            } else {
                close()
            }
            return nil
        case kVK_ANSI_V where command && [.codes, .scanning].contains(model.screen) && model.renaming == nil && model.clipboardHoldsAccount:
            model.paste()
            return nil
        case kVK_Return where model.screen == .locked:
            model.unlock()
            return nil
        case _ where model.renaming != nil || model.deleting != nil || model.screen != .codes:
            return event
        case kVK_DownArrow:
            model.moveSelection(1)
            return nil
        case kVK_UpArrow:
            model.moveSelection(-1)
            return nil
        case kVK_Return, kVK_ANSI_KeypadEnter:
            guard let account = model.selected else { return event }
            model.copy(account)
            return nil
        default:
            return event
        }
    }
}
