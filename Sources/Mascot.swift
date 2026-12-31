import SwiftUI

extension Color {
    static let brass = Color(red: 0.98, green: 0.76, blue: 0.27)
    static let brassDeep = Color(red: 0.90, green: 0.58, blue: 0.13)
    static let onBrass = Color(red: 0.24, green: 0.14, blue: 0.01)
}

/// A small brass padlock with a life of its own. A mood is how it looks for a while,
/// a move is something it does once.
struct Mascot: View {
    enum Mood { case calm, happy, puzzled, alarmed, sleepy, party }
    enum Move { case arrive, hop, shake, poke, nod, perk, party }
    struct Beat: Equatable { var move: Move; var count: Int }

    var mood: Mood = .calm
    /// Where to look, each axis in -1...1.
    var gaze: CGSize = .zero
    var beat: Beat?
    /// Nothing moves while this is false, so a closed panel costs nothing.
    var isAwake = true

    private struct Pose: Equatable {
        var x: CGFloat = 0, y: CGFloat = 0
        var width: CGFloat = 1, height: CGFloat = 1
        var tilt: Double = 0
        /// Extra lift of the shackle. It swings looser than the body, so it lags behind.
        var lid: CGFloat = 0
    }

    @State private var pose = Pose()
    @State private var breathIn = false
    @State private var eyesShut = false
    @State private var glance = CGSize.zero
    @State private var shiver: CGFloat = 0
    @State private var burst = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var look: CGSize {
        CGSize(width: min(max(gaze.width + glance.width, -1), 1), height: min(max(gaze.height + glance.height, -1), 1))
    }

    var body: some View {
        ZStack {
            if burst > 0 { Burst().id(burst) }
            if mood == .party, isAwake, !reduceMotion { Confetti() }
            lock
                .scaleEffect(x: pose.width * (breathIn ? 0.985 : 1), y: pose.height * (breathIn ? 1.03 : 1), anchor: .bottom)
                .rotationEffect(.degrees(pose.tilt + (reduceMotion ? 0 : look.width * 4)), anchor: .bottom)
                .offset(x: pose.x + shiver, y: pose.y)
        }
        .frame(width: 46, height: 46)
        .task(id: beat) { if isAwake, let beat { try? await perform(beat.move) } }
        .task(id: isAwake) { if isAwake { try? await live() } }
        .task(id: isAwake) { if isAwake, !reduceMotion { try? await breathe() } }
        .task(id: isAwake && mood == .alarmed) { if isAwake, mood == .alarmed, !reduceMotion { try? await tremble() } }
        .accessibilityHidden(true)
    }

    private var isSmiling: Bool { mood == .happy || mood == .party }

    // MARK: Drawing

    private var lock: some View {
        ZStack {
            Shackle()
                .stroke(LinearGradient(colors: [Color(white: 0.90), Color(white: 0.62)], startPoint: .top, endPoint: .bottom),
                        style: StrokeStyle(lineWidth: 5, lineCap: .round))
                .frame(width: 19, height: 20)
                .rotationEffect(.degrees(mood == .happy ? 18 : 0), anchor: .bottomTrailing)
                .offset(y: mood == .happy ? -15 : -11)
                .offset(y: -pose.lid)
                .animation(.spring(duration: 0.5, bounce: 0.65), value: pose.lid)

            if mood == .party {
                PartyHat()
                    .offset(y: -pose.lid)
                    .animation(.spring(duration: 0.5, bounce: 0.65), value: pose.lid)
                    .rotationEffect(.degrees(9), anchor: .bottom)
                    .offset(x: 2, y: -21)
                    .transition(.scale(scale: 0.2, anchor: .bottom).combined(with: .opacity))
            }

            RoundedRectangle(cornerRadius: 11.5, style: .continuous)
                .fill(LinearGradient(colors: [.brass, .brassDeep], startPoint: .top, endPoint: .bottom)
                    .shadow(.inner(color: .white.opacity(0.55), radius: 2.5, y: 2))
                    .shadow(.inner(color: Color(red: 0.62, green: 0.32, blue: 0).opacity(0.35), radius: 3, y: -2.5)))
                .overlay { face }
                .frame(width: 38, height: 29)
                .offset(y: 7)
        }
        .frame(width: 46, height: 46)
    }

    private var face: some View {
        ZStack {
            HStack(spacing: 17) {
                ForEach(0..<2, id: \.self) { _ in
                    Ellipse().fill(Color(red: 1, green: 0.42, blue: 0.32)).frame(width: 6, height: 3.6)
                }
            }
            .blur(radius: 0.6)
            .opacity(isSmiling ? 0.6 : 0)
            .offset(y: 5)
            HStack(spacing: 6) {
                eye(raised: mood == .puzzled)
                eye(raised: false)
            }
        }
        .offset(x: look.width * 4, y: look.height * 3)
    }

    @ViewBuilder private func eye(raised: Bool) -> some View {
        if isSmiling {
            Smile()
                .stroke(Color.onBrass, style: StrokeStyle(lineWidth: 2.6, lineCap: .round))
                .frame(width: 8, height: 5)
                .transition(.scale(scale: 0.4).combined(with: .opacity))
        } else {
            let size: CGSize = switch mood {
            case .alarmed: CGSize(width: 9, height: 12.5)
            case .puzzled where raised: CGSize(width: 8.5, height: 12.5)
            case .puzzled: CGSize(width: 7, height: 8.5)
            default: CGSize(width: 7.5, height: 11)
            }
            Capsule()
                .fill(Color.onBrass)
                .overlay(alignment: .top) {
                    ZStack {
                        Circle().fill(.white).frame(width: 3.2, height: 3.2)
                        Circle().fill(.white.opacity(0.7)).frame(width: 1.4, height: 1.4).offset(x: -1.8, y: 3.4)
                    }
                    .offset(x: look.width * 1.2 + 0.8, y: 2 + look.height)
                }
                .frame(width: size.width, height: size.height)
                .scaleEffect(y: eyesShut ? 0.12 : mood == .sleepy ? 0.34 : 1, anchor: mood == .sleepy ? .bottom : .center)
                .offset(y: raised ? -1.6 : 0)
                .transition(.scale(scale: 0.4).combined(with: .opacity))
        }
    }

    // MARK: Things it does once

    /// Each step starts from wherever the last one had got to, so moves can interrupt each other.
    private func perform(_ move: Move) async throws {
        if reduceMotion { return }
        func go(_ next: Pose, _ animation: Animation, for seconds: Double = 0) async throws {
            withAnimation(animation) { pose = next }
            try await Task.sleep(for: .seconds(seconds))
            // The sleep may have ended just before a newer move took over.
            try Task.checkCancellation()
        }
        let settle = Animation.spring(duration: 0.5, bounce: 0.6)
        switch move {
        case .arrive:
            // Drops out of the menu bar and lands with a squash.
            withTransaction(\.disablesAnimations, true) { pose = Pose(y: -40, width: 0.8, height: 1.3, lid: 4) }
            try await Task.sleep(for: .milliseconds(50))
            try await go(Pose(y: 0, width: 0.92, height: 1.12, lid: 3), .easeIn(duration: 0.15), for: 0.15)
            try await go(Pose(width: 1.24, height: 0.72, lid: -3), .easeOut(duration: 0.07), for: 0.07)
            try await go(Pose(), settle)
        case .hop:
            burst += 1
            try await go(Pose(width: 1.17, height: 0.78, lid: -2), .easeOut(duration: 0.08), for: 0.08)
            try await go(Pose(y: -7, width: 0.92, height: 1.1, tilt: 6, lid: 1), .easeOut(duration: 0.16), for: 0.17)
            try await go(Pose(width: 0.97, height: 1.05), .easeIn(duration: 0.11), for: 0.11)
            try await go(Pose(width: 1.18, height: 0.8, lid: -2), .easeOut(duration: 0.06), for: 0.06)
            try await go(Pose(), settle)
        case .shake:
            for side in [1.0, -1, 0.7, -0.5] {
                try await go(Pose(x: 5 * side, tilt: 5 * side), .easeInOut(duration: 0.075), for: 0.075)
            }
            try await go(Pose(), settle)
        case .party:
            // A little dance, side to side.
            for side in [-1.0, 1, -1, 1] {
                try await go(Pose(width: 1.12, height: 0.86, tilt: 4 * side, lid: -1), .easeOut(duration: 0.08), for: 0.08)
                try await go(Pose(x: 4 * side, y: -4, width: 0.96, height: 1.04, tilt: 13 * side), .easeOut(duration: 0.17), for: 0.18)
                try await go(Pose(x: 3 * side, tilt: 8 * side), .easeIn(duration: 0.1), for: 0.1)
            }
            try await go(Pose(), settle)
        case .poke:
            try await go(Pose(width: 1.3, height: 0.62, lid: -3), .easeOut(duration: 0.07), for: 0.08)
            try await go(Pose(), .spring(duration: 0.6, bounce: 0.72))
        case .nod:
            try await go(Pose(width: 1.06, height: 0.91, lid: -1), .easeOut(duration: 0.05), for: 0.05)
            try await go(Pose(), .spring(duration: 0.35, bounce: 0.6))
        case .perk:
            try await go(Pose(y: -3, width: 0.94, height: 1.12, lid: 2), .spring(duration: 0.18, bounce: 0.2), for: 0.14)
            try await go(Pose(), settle)
        }
    }

    // MARK: Things it does all the time

    private func live() async throws {
        defer { glance = .zero }
        while true {
            try await Task.sleep(for: .seconds(.random(in: mood == .sleepy ? 1.2...2.2 : 1.8...4)))
            if !reduceMotion, mood == .calm, Bool.random() {
                withAnimation(.spring(duration: 0.22, bounce: 0.2)) {
                    glance = CGSize(width: .random(in: -0.9...0.9), height: .random(in: -0.5...0.4))
                }
                try await Task.sleep(for: .seconds(.random(in: 0.5...1)))
                withAnimation(.spring(duration: 0.25, bounce: 0.2)) { glance = .zero }
            }
            for _ in 0..<(Int.random(in: 0..<4) == 0 ? 2 : 1) {
                withAnimation(.easeIn(duration: 0.06)) { eyesShut = true }
                try? await Task.sleep(for: .milliseconds(mood == .sleepy ? 320 : 95))
                withAnimation(.easeOut(duration: 0.11)) { eyesShut = false }
                try await Task.sleep(for: .milliseconds(130))
            }
        }
    }

    private func breathe() async throws {
        while true {
            let pace = mood == .sleepy ? 2.4 : 1.5
            withAnimation(.easeInOut(duration: pace)) { breathIn.toggle() }
            try await Task.sleep(for: .seconds(pace))
        }
    }

    private func tremble() async throws {
        defer { withAnimation(.easeOut(duration: 0.1)) { shiver = 0 } }
        // Runs until the task is cancelled. A task keeps the view it started with, so checking isAwake here
        // would never see the panel close.
        while true {
            withAnimation(.linear(duration: 0.045)) { shiver = shiver > 0 ? -0.7 : 0.7 }
            try await Task.sleep(for: .milliseconds(45))
        }
    }
}

/// Sparks thrown out by a hop.
private struct Burst: View {
    @State private var out = false

    var body: some View {
        ZStack {
            ForEach(0..<10, id: \.self) { i in
                // Fanned over the top and sides. Straight down is where the countdown sits.
                let angle = Double.pi * (1.08 + 0.84 * Double(i) / 9) + (i.isMultiple(of: 2) ? 0.05 : -0.05) - (i == 0 ? 0.25 : 0)
                let reach: CGFloat = i.isMultiple(of: 2) ? 44 : 33
                Spark()
                    .fill(i.isMultiple(of: 3) ? Color.brassDeep : .brass)
                    .frame(width: i.isMultiple(of: 2) ? 13 : 9, height: i.isMultiple(of: 2) ? 13 : 9)
                    .rotationEffect(.degrees(out ? 120 : 0))
                    .scaleEffect(out ? 0.3 : 1)
                    .offset(x: cos(angle) * (out ? reach * 1.35 : 14), y: sin(angle) * (out ? reach * 0.72 : 10) + (out ? 8 : 4))
                    .opacity(out ? 0 : 1)
            }
        }
        .onAppear { withAnimation(.easeOut(duration: 0.8)) { out = true } }
        .allowsHitTesting(false)
    }
}

/// Paper bits thrown up from behind the padlock, falling back down.
private struct Confetti: View {
    @State private var start = Date.now
    private static let colors: [Color] = [.brass, Color(red: 1, green: 0.42, blue: 0.36), Color(red: 0.27, green: 0.72, blue: 0.62),
                                          Color(red: 0.36, green: 0.56, blue: 0.96), Color(red: 0.72, green: 0.48, blue: 0.93)]
    private static let size = CGSize(width: 300, height: 190)

    var body: some View {
        TimelineView(.animation) { time in
            let age = time.date.timeIntervalSince(start)
            Canvas { canvas, size in
                // Two pops, the second one smaller.
                for (pop, count) in [(0.0, 34), (0.62, 20)] where age > pop {
                    for i in 0..<count { draw(i, age - pop, first: pop == 0, in: size, on: canvas) }
                }
            }
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .allowsHitTesting(false)
    }

    private func draw(_ i: Int, _ t: Double, first: Bool, in size: CGSize, on canvas: GraphicsContext) {
        // The same scatter every time, without a pattern you could see.
        func chance(_ salt: Double) -> Double { let x = sin(Double(i) * 12.9898 + salt * 78.233 + (first ? 0 : 5)) * 43758.5453; return x - x.rounded(.down) }
        let life = 1.3 + 0.7 * chance(1)
        guard t < life else { return }
        let side = i.isMultiple(of: 2) ? 1.0 : -1
        // Air slows the sideways flight, so the bits end up fluttering down.
        let x = side * (40 + 150 * chance(2)) * (1 - exp(-2.4 * t)) * (first ? 1 : 0.8) + 3 * sin(t * 9 + 6 * chance(3))
        let y = -(70 + 110 * chance(4)) * (1 - exp(-3.2 * t)) * 0.42 + 62 * t * t * (0.6 + 0.5 * chance(5))
        var bit = canvas
        bit.translateBy(x: size.width / 2 + x, y: size.height / 2 + y)
        bit.rotate(by: .radians(6.3 * chance(6) + t * (4 + 6 * chance(7)) * side))
        // Turning over as it falls.
        bit.scaleBy(x: 1, y: 0.25 + 0.75 * abs(cos(t * (5 + 5 * chance(8)) + 6 * chance(9))))
        bit.opacity = min(1, (life - t) / 0.45)
        let box = CGRect(x: -2.6, y: -1.9, width: 5.2 + 1.6 * chance(10), height: 3.8)
        bit.fill(i.isMultiple(of: 3) ? Path(ellipseIn: box) : Path(box), with: .color(Self.colors[i % Self.colors.count]))
    }
}

/// Only comes out for lucky codes.
private struct PartyHat: View {
    var body: some View {
        ZStack(alignment: .top) {
            Cone()
                .fill(LinearGradient(colors: [Color(red: 0.45, green: 0.62, blue: 1), Color(red: 0.30, green: 0.42, blue: 0.90)], startPoint: .top, endPoint: .bottom))
                .overlay {
                    VStack(spacing: 2.2) {
                        ForEach(0..<3, id: \.self) { _ in Rectangle().fill(.white.opacity(0.9)).frame(height: 1.5) }
                    }
                    .rotationEffect(.degrees(-14))
                    .offset(y: 2)
                    .mask { Cone() }
                }
                .frame(width: 14, height: 14)
            Circle().fill(Color(red: 1, green: 0.42, blue: 0.36)).frame(width: 5, height: 5).offset(y: -2)
        }
        .frame(width: 14, height: 14)
    }
}

private struct Cone: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.midX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - 1.5))
        p.addQuadCurve(to: CGPoint(x: r.minX, y: r.maxY - 1.5), control: CGPoint(x: r.midX, y: r.maxY + 1.5))
        p.closeSubpath()
        return p
    }
}

/// A four-pointed star.
private struct Spark: Shape {
    func path(in r: CGRect) -> Path {
        let c = CGPoint(x: r.midX, y: r.midY)
        var p = Path()
        p.move(to: CGPoint(x: c.x, y: r.minY))
        let waist = r.width * 0.11
        for (point, side) in [(CGPoint(x: r.maxX, y: c.y), CGSize(width: 1, height: -1)), (CGPoint(x: c.x, y: r.maxY), CGSize(width: 1, height: 1)),
                              (CGPoint(x: r.minX, y: c.y), CGSize(width: -1, height: 1)), (CGPoint(x: c.x, y: r.minY), CGSize(width: -1, height: -1))] {
            p.addQuadCurve(to: point, control: CGPoint(x: c.x + side.width * waist, y: c.y + side.height * waist))
        }
        return p
    }
}

private struct Shackle: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX, y: r.minY + r.width / 2))
        p.addArc(center: CGPoint(x: r.midX, y: r.minY + r.width / 2), radius: r.width / 2,
                 startAngle: .degrees(180), endAngle: .degrees(0), clockwise: false)
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
        return p
    }
}

private struct Smile: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.maxY))
        p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.maxY), control: CGPoint(x: r.midX, y: r.minY - r.height * 0.7))
        return p
    }
}
