import AppKit

/// The padlock in the menu bar. It blinks now and then, wobbles when the panel tucks itself
/// away, and smiles with its shackle open after you copy a code.
@MainActor
final class MenuBarFace {
    enum Eyes { case open, shut, happy }

    /// What it is showing now.
    private(set) var eyes = Eyes.open
    private(set) var squash: CGFloat = 1
    var showsChevron: Bool { button.image === Self.chevron }
    private let button: NSStatusBarButton
    private var life: Task<Void, Never>?
    private var still: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    init(button: NSStatusBarButton) {
        self.button = button
        button.wantsLayer = true
        draw()
        life = Task { try? await idle() }
    }

    func panelOpened() {
        life?.cancel()
        crossfade()
        button.image = Self.chevron
    }

    func panelClosed(afterCopy: Bool) {
        life?.cancel()
        crossfade()
        draw(eyes: afterCopy ? .happy : .open, unlocked: afterCopy ? 1 : 0)
        life = Task { try? await settle(afterCopy: afterCopy) }
    }

    // MARK: Motion

    /// A sleep that has just ended can no longer be cancelled, so a replaced animation could still
    /// draw one last frame over whatever took its place. Checking again here rules that out.
    private func pause(_ seconds: Double, tolerance: Double = 0) async throws {
        try await Task.sleep(for: .seconds(seconds), tolerance: .seconds(tolerance))
        try Task.checkCancellation()
    }

    private func settle(afterCopy: Bool) async throws {
        try await pause(0.11)
        if !still { try await wobble(eyes: afterCopy ? .happy : .open, unlocked: afterCopy ? 1 : 0) }
        if afterCopy {
            try await pause(1.3)
            try await lock()
        }
        try await idle()
    }

    private func idle() async throws {
        while true {
            try await pause(.random(in: 4...9), tolerance: 0.5)
            if still { continue }
            for _ in 0..<(Int.random(in: 0..<4) == 0 ? 2 : 1) {
                draw(eyes: .shut)
                try await pause(0.11)
                draw()
                try await pause(0.12)
            }
        }
    }

    private func wobble(eyes: Eyes, unlocked: CGFloat) async throws {
        try await frames(0.55) { [self] t in
            draw(eyes: eyes, unlocked: unlocked, squash: 1 - (unlocked > 0 ? 0.15 : 0.24) * exp(-6.5 * t) * cos(23 * t))
        }
        draw(eyes: eyes, unlocked: unlocked)
    }

    private func lock() async throws {
        if !still {
            try await frames(0.14) { [self] t in draw(eyes: .happy, unlocked: 1 - t / 0.14) }
            try await frames(0.4) { [self] t in draw(eyes: .open, squash: 1 - 0.16 * exp(-8 * t) * cos(24 * t)) }
        }
        draw()
    }

    private func frames(_ length: Double, _ step: (Double) -> Void) async throws {
        let start = CACurrentMediaTime()
        while true {
            let t = CACurrentMediaTime() - start
            if t >= length { return }
            step(t)
            try await pause(0.016)
        }
    }

    private func crossfade() {
        let fade = CATransition()
        fade.type = .fade
        fade.duration = 0.16
        button.layer?.add(fade, forKey: "swap")
    }

    // MARK: Drawing

    private static let chevron = NSImage(systemSymbolName: "chevron.up", accessibilityDescription: "Close Dozelock")!
        .withSymbolConfiguration(.init(pointSize: 11, weight: .bold))!

    /// `unlocked` swings the shackle open, `squash` below 1 presses the padlock flat.
    private func draw(eyes: Eyes = .open, unlocked: CGFloat = 0, squash: CGFloat = 1) {
        self.eyes = eyes
        self.squash = squash
        button.image = Self.image(eyes: eyes, unlocked: unlocked, squash: squash)
    }

    static func image(eyes: Eyes, unlocked: CGFloat, squash: CGFloat) -> NSImage {
        let image = NSImage(size: NSSize(width: 22, height: 22), flipped: false) { _ in
            let stage = NSAffineTransform()
            stage.translateX(by: 11, yBy: 2)
            stage.scaleX(by: 1 + (1 - squash) * 0.7, yBy: squash)
            stage.translateX(by: -9, yBy: -1)
            stage.concat()

            NSGraphicsContext.saveGraphicsState()
            let swing = NSAffineTransform()
            swing.translateX(by: 12.4, yBy: 9.5 + 1.4 * unlocked)
            swing.rotate(byDegrees: -20 * unlocked)
            swing.translateX(by: -12.4, yBy: -9.5)
            swing.concat()
            let shackle = NSBezierPath()
            shackle.lineWidth = 1.7
            shackle.move(to: NSPoint(x: 5.6, y: 9.5))
            shackle.line(to: NSPoint(x: 5.6, y: 12.6))
            shackle.appendArc(withCenter: NSPoint(x: 9, y: 12.6), radius: 3.4, startAngle: 180, endAngle: 0, clockwise: true)
            shackle.line(to: NSPoint(x: 12.4, y: 9.5))
            NSColor.black.setStroke()
            shackle.stroke()
            NSGraphicsContext.restoreGraphicsState()

            NSColor.black.setFill()
            NSBezierPath(roundedRect: NSRect(x: 2, y: 1, width: 14, height: 10.4), xRadius: 3.8, yRadius: 3.8).fill()

            // The eyes are holes, so the menu bar shows through.
            NSGraphicsContext.current?.compositingOperation = .destinationOut
            for x in [6.7, 11.3] {
                switch eyes {
                case .open:
                    NSBezierPath(roundedRect: NSRect(x: x - 1, y: 4.2, width: 2, height: 3.8), xRadius: 1, yRadius: 1).fill()
                case .shut:
                    NSBezierPath(roundedRect: NSRect(x: x - 1.2, y: 5.6, width: 2.4, height: 1.1), xRadius: 0.55, yRadius: 0.55).fill()
                case .happy:
                    let smile = NSBezierPath()
                    smile.lineWidth = 1.15
                    smile.lineCapStyle = .round
                    let x = x < 9 ? x - 0.5 : x + 0.5
                    smile.move(to: NSPoint(x: x - 1.5, y: 5.3))
                    smile.curve(to: NSPoint(x: x + 1.5, y: 5.3), controlPoint1: NSPoint(x: x - 0.9, y: 7.1), controlPoint2: NSPoint(x: x + 0.9, y: 7.1))
                    smile.stroke()
                }
            }
            return true
        }
        image.isTemplate = true
        return image
    }
}
