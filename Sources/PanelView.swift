import ServiceManagement
import SwiftUI

enum Metrics {
    static let width: CGFloat = 304
    static let radius: CGFloat = 28
    /// Transparent space around the card, room for its shadow and spring overshoot.
    static let margin: CGFloat = 46
    static let topGap: CGFloat = 5
    static let row: CGFloat = 48
    static let visibleRows: CGFloat = 6.5
    static let window = CGSize(width: width + margin * 2, height: 620)
}

/// The transparent window's content. The card springs out of the menu bar icon.
struct PanelRoot: View {
    var model: Model
    /// Horizontal position of the menu bar icon within the card, 0...1.
    var origin: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // Width and height ride different springs, so the card pours out of the icon like jelly.
        let away = !model.isOpen && !reduceMotion
        let anchor = UnitPoint(x: origin, y: 0)
        Card(model: model)
            .scaleEffect(x: away ? 0.5 : 1, anchor: anchor)
            .animation(model.isOpen ? .spring(duration: 0.34, bounce: 0.24) : .smooth(duration: 0.2), value: model.isOpen)
            .scaleEffect(y: away ? 0.24 : 1, anchor: anchor)
            .animation(model.isOpen ? .spring(duration: 0.44, bounce: 0.28) : .smooth(duration: 0.2), value: model.isOpen)
            .padding(.top, Metrics.topGap)
            .padding(.horizontal, Metrics.margin)
            .frame(width: Metrics.window.width, height: Metrics.window.height, alignment: .top)
    }
}

private struct Card: View {
    @Bindable var model: Model
    @FocusState private var searching: Bool

    var body: some View {
        VStack(spacing: 0) {
            header
            if let notice = model.notice {
                Text(notice.text)
                    .font(.system(size: 12))
                    .foregroundStyle(notice.isError ? AnyShapeStyle.error : AnyShapeStyle.quiet)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 22)
                    .padding(.bottom, 8)
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
            }
            switch model.screen {
            case .scanning: ScanView(model: model).transition(.blurReplace)
            case .codes where model.accounts.isEmpty: Welcome(model: model).transition(.blurReplace)
            case .codes: codes.transition(.blurReplace)
            }
        }
        .frame(width: Metrics.width)
        .background { CardGlass() }
        .clipShape(RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous))
        .background { CardShadow() }
        // On the whole card, so its height springs together with the rows inside it.
        .animation(.spring(duration: 0.35, bounce: 0.15), value: model.matches.map(\.id))
        .onGeometryChange(for: CGSize.self) { $0.size } action: { PanelController.cardSize = $0 }
        .onChange(of: model.isOpen, initial: true) { _, open in searching = open }
        .onChange(of: model.renaming) { _, id in if id == nil { searching = true } }
        .onChange(of: model.screen) { _, screen in if screen == .codes { searching = true } }
    }

    private var header: some View {
        VStack(spacing: -5) {
            Mascot(mood: model.mood, gaze: model.gaze, beat: model.beat, isAwake: model.isOpen)
                .animation(.spring(duration: 0.35, bounce: 0.35), value: model.mood)
                .contentShape(.rect)
                .onTapGesture { model.poke() }
                .onHover { if $0 { model.play(.perk) } }
                .zIndex(1)
            Chip(model: model)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 15)
        .padding(.bottom, 10)
        .overlay(alignment: .topTrailing) {
            OptionsMenu(model: model).padding(10)
        }
    }

    private var codes: some View {
        VStack(spacing: 0) {
            CodeList(model: model)
            searchBar
        }
    }

    private var searchBar: some View {
        HStack(spacing: 4) {
            AddMenu(model: model)
            TextField("Search codes", text: $model.query)
                .textFieldStyle(.plain)
                .font(.system(size: 14))
                .focused($searching)
                // Text fields sit their text high. This puts the letters level with the plus.
                .padding(.top, 3)
            Button {
                if let account = model.selected { model.copy(account) }
            } label: {
                Image(systemName: model.copied == nil ? "doc.on.doc.fill" : "checkmark")
                    .contentTransition(.symbolEffect(.replace))
                    .symbolEffect(.bounce, value: model.copied)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color.onBrass)
                    .frame(width: 28, height: 28)
                    .background(Color.brass, in: .circle)
                    .contentShape(.circle)
            }
            .buttonStyle(Springy())
            .disabled(model.selected == nil)
            .opacity(model.selected == nil ? 0.4 : 1)
            .help("Copy the selected code (Return)")
            .accessibilityLabel("Copy selected code")
        }
        .padding(4)
        .modifier(Inset(shape: Capsule()))
        .padding(10)
    }
}

// MARK: - Surfaces

private struct CardGlass: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous)
        // The wash keeps small text readable over busy windows. It is a layer of its own because
        // the system drops a glass tint, and turns gray, whenever the panel isn't the key window.
        Color.clear
            .glassEffect(.regular, in: shape)
            .overlay { shape.fill(scheme == .dark ? Color(white: 0.11).opacity(0.78) : .white.opacity(0.78)) }
    }
}

/// A shadow with the card's own area cut out, so it never darkens the glass.
private struct CardShadow: View {
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous)
        shape.fill(.black)
            .shadow(color: .black.opacity(0.22), radius: 18, y: 9)
            .shadow(color: .black.opacity(0.14), radius: 1.5)
            .overlay { shape.fill(.black).blendMode(.destinationOut) }
            .compositingGroup()
            .allowsHitTesting(false)
    }
}

/// The raised pills and circles inside the card.
private struct Inset<S: InsettableShape>: ViewModifier {
    var shape: S
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        content.background {
            shape.fill(scheme == .dark ? Color.white.opacity(0.08) : .white.opacity(0.75))
                .shadow(color: .black.opacity(scheme == .dark ? 0.2 : 0.07), radius: 4, y: 2)
            shape.strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
        }
    }
}

private struct Springy: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.88 : 1)
            .animation(.spring(duration: 0.25, bounce: 0.45), value: configuration.isPressed)
    }
}

private extension AnyShapeStyle {
    static let quiet = AnyShapeStyle(.secondary)
    static let error = AnyShapeStyle(Color(nsColor: .systemRed))
}

// MARK: - Countdown chip

/// Sits under the padlock and drains as the current codes run out.
private struct Chip: View {
    var model: Model

    var body: some View {
        // Keep counting when a search finds nothing.
        let account = model.selected ?? model.accounts.first
        let period = account?.period ?? 30
        let left = account?.secondsLeft(at: model.now) ?? period
        let urgent = account != nil && left <= 5
        return label(left: left)
            .font(.system(size: 13, weight: .semibold, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(urgent && model.copied == nil ? AnyShapeStyle.error : AnyShapeStyle(.primary))
            .padding(.horizontal, 13)
            .frame(minWidth: 54)
            .frame(height: 25)
            .background(alignment: .leading) {
                if account != nil, model.screen == .codes {
                    GeometryReader { box in
                        Rectangle()
                            .fill(urgent ? Color.red.opacity(0.16) : Color.brass.opacity(0.34))
                            .frame(width: box.size.width * CGFloat(left - 1) / CGFloat(period))
                            .animation(left == period ? .spring(duration: 0.5) : .linear(duration: 1), value: left)
                    }
                }
            }
            .clipShape(.capsule)
            .modifier(Inset(shape: Capsule()))
            // A heartbeat in the last seconds, and a pop when a code is copied.
            .scaleEffect(model.copied != nil ? 1.08 : urgent && !left.isMultiple(of: 2) ? 1.07 : 1)
            .animation(.spring(duration: 0.4, bounce: 0.5), value: left)
            .animation(.spring(duration: 0.4, bounce: 0.5), value: model.copied)
    }

    @ViewBuilder private func label(left: Int) -> some View {
        if model.copied != nil {
            Text("Copied").transition(.blurReplace)
        } else if model.screen == .scanning {
            Text("Scanning").transition(.blurReplace)
        } else if model.accounts.isEmpty {
            Text("Dozelock").transition(.blurReplace)
        } else {
            Text("\(left)s")
                .contentTransition(.numericText(countsDown: true))
                .animation(.snappy, value: left)
                .transition(.blurReplace)
                .accessibilityLabel("\(left) seconds left")
        }
    }
}

// MARK: - Codes

private struct CodeList: View {
    var model: Model
    @Namespace private var highlight
    @State private var position = ScrollPosition(edge: .top)
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let list = model.matches
        let height = min(CGFloat(max(list.count, 1)), Metrics.visibleRows) * Metrics.row
        let overflows = CGFloat(list.count) > Metrics.visibleRows
        ScrollViewReader { scroller in
            Group {
                if model.settled {
                    ScrollView { rows(list) }
                        .contentMargins(.bottom, overflows ? 10 : 0, for: .scrollContent)
                        .scrollPosition($position)
                        .scrollIndicators(.never)
                        .scrollBounceBehavior(.basedOnSize)
                        .onAppear { if let id = model.selection { show(id, scroller) } }
                } else {
                    // A scroll view drifts by a few points while the opening spring stretches it.
                    rows(list).frame(height: height, alignment: .top)
                }
            }
            .transition(.identity)
            .overlay {
                if list.isEmpty {
                    Text("Nothing matches “\(model.query)”")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .padding(.horizontal, 24)
                        .transition(.opacity)
                }
            }
            .frame(height: height)
            .mask {
                VStack(spacing: 0) {
                    Color.black
                    LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                        .frame(height: overflows ? 22 : 0)
                }
            }
            .onChange(of: model.selection) { _, id in
                guard let id else { return }
                withAnimation(.snappy(duration: 0.2)) { show(id, scroller) }
            }
            .onChange(of: list.count) {
                // A row that was just added can only be scrolled to once it has been laid out.
                Task {
                    try? await Task.sleep(for: .milliseconds(60))
                    guard let id = model.selection else { return }
                    withAnimation(.snappy(duration: 0.3)) { show(id, scroller) }
                }
            }
        }
        .padding(.horizontal, 8)
        .animation(.spring(duration: 0.28, bounce: 0.2), value: model.selection)
    }

    private func rows(_ list: [Account]) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(list.enumerated()), id: \.element.id) { index, account in
                Row(model: model, account: account, highlight: highlight)
                    .offset(y: model.arrived || reduceMotion ? 0 : 26)
                    .opacity(model.arrived ? 1 : 0)
                    .animation(.spring(duration: 0.4, bounce: 0.36).delay(0.03 + 0.022 * Double(min(index, 7))),
                               value: model.arrived)
                    .id(account.id)
                    .transition(.opacity.combined(with: .scale(scale: 0.94)))
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func show(_ id: Account.ID, _ scroller: ScrollViewProxy) {
        if id == model.matches.first?.id { position.scrollTo(edge: .top) } else { scroller.scrollTo(id) }
    }
}

private struct Row: View {
    var model: Model
    var account: Account
    var highlight: Namespace.ID

    private var isSelected: Bool { model.selected?.id == account.id }
    private var isCopied: Bool { model.copied == account.id }

    var body: some View {
        Group {
            if model.deleting == account.id {
                confirmation
            } else if model.renaming == account.id {
                RenameField(model: model, account: account)
            } else {
                Button { model.copy(account) } label: { content }
                    .buttonStyle(RowPress())
                    .accessibilityLabel("Copy code for \(account.title) \(account.subtitle)")
            }
        }
        .padding(.horizontal, 9)
        .frame(height: Metrics.row)
        .background {
            if isSelected {
                RoundedRectangle(cornerRadius: 15, style: .continuous)
                    .fill(isCopied ? Color.brass.opacity(0.3) : Color.primary.opacity(0.065))
                    .matchedGeometryEffect(id: "selection", in: highlight)
            }
        }
        .contentShape(.rect)
        .onHover { if $0 { model.hover(account.id) } }
        .contextMenu {
            Button("Copy Code") { model.copy(account) }
            Button("Rename") { model.renaming = account.id }
            Divider()
            Button("Delete…", role: .destructive) { withAnimation(.snappy) { model.deleting = account.id } }
        }
    }

    private var content: some View {
        let code = account.code(at: model.now)
        return HStack(spacing: 10) {
            Badge(title: account.title)
            VStack(alignment: .leading, spacing: 1) {
                Text(account.title).font(.system(size: 13, weight: .medium)).truncationMode(.tail)
                if !account.subtitle.isEmpty {
                    Text(account.subtitle).font(.system(size: 11)).foregroundStyle(.secondary)
                }
            }
            .lineLimit(1)
            .truncationMode(.middle)
            Spacer(minLength: 6)
            Text(spaced(code))
                .font(.system(size: 17, weight: .medium, design: .rounded))
                .monospacedDigit()
                .contentTransition(.numericText())
                .animation(.spring(duration: 0.45, bounce: 0.2), value: code)
                .fixedSize()
                .scaleEffect(isCopied ? 1.1 : 1, anchor: .trailing)
                .animation(.spring(duration: 0.4, bounce: 0.55), value: isCopied)
        }
        .contentShape(.rect)
    }

    private var confirmation: some View {
        HStack(spacing: 8) {
            Text("Delete \(account.title) from this Mac?")
                .font(.system(size: 12, weight: .medium))
                .lineLimit(2)
            Spacer(minLength: 0)
            Button("Cancel") { withAnimation(.snappy) { model.deleting = nil } }
            Button("Delete", role: .destructive) { model.delete(account.id) }
                .tint(.red)
                .buttonStyle(.borderedProminent)
        }
        .controlSize(.small)
        .buttonBorderShape(.capsule)
    }
}

private struct RowPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.spring(duration: 0.25, bounce: 0.4), value: configuration.isPressed)
    }
}

private struct RenameField: View {
    var model: Model
    var account: Account
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 10) {
            Badge(title: text.isEmpty ? account.title : text)
            TextField("Name", text: $text)
                .textFieldStyle(.plain)
                .font(.system(size: 13, weight: .medium))
                .focused($focused)
                .onSubmit { model.rename(account.id, to: text) }
            Button("Save") { model.rename(account.id, to: text) }
                .controlSize(.small)
                .buttonBorderShape(.capsule)
        }
        .onAppear {
            text = account.title
            focused = true
        }
    }
}

/// First letter on a color that stays the same for a given name.
private struct Badge: View {
    var title: String

    var body: some View {
        let seed = title.unicodeScalars.reduce(UInt32(7)) { ($0 &* 31) &+ $1.value }
        // Golden-ratio steps keep similar names from landing on similar colors.
        let hue = (Double(seed % 9973) * 0.618034).truncatingRemainder(dividingBy: 1)
        Text(title.prefix(1).uppercased())
            .font(.system(size: 13, weight: .bold, design: .rounded))
            .foregroundStyle(.white)
            .frame(width: 28, height: 28)
            .background(Color(hue: hue, saturation: 0.55, brightness: 0.66).gradient, in: .circle)
            .accessibilityHidden(true)
    }
}

// MARK: - Adding accounts

private struct Welcome: View {
    var model: Model

    var body: some View {
        VStack(spacing: 14) {
            VStack(spacing: 5) {
                Text("Bring your codes over")
                    .font(.system(size: 15, weight: .semibold))
                Text("On your phone, open Google Authenticator, then the menu › Transfer accounts › Export accounts.")
                    .font(.system(size: 12.5))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 16)
            HStack(spacing: 4) {
                AddMenu(model: model)
                Button { model.startScanning() } label: {
                    Label("Scan the QR code", systemImage: "qrcode.viewfinder")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color.onBrass)
                        .frame(maxWidth: .infinity)
                        .frame(height: 28)
                        .background(Color.brass, in: .capsule)
                        .contentShape(.capsule)
                }
                .buttonStyle(Springy())
            }
            .padding(4)
            .modifier(Inset(shape: Capsule()))
        }
        .padding(.horizontal, 10)
        .padding(.bottom, 10)
    }
}

private struct ScanView: View {
    var model: Model

    var body: some View {
        VStack(spacing: 10) {
            ZStack {
                Color.black.opacity(0.85)
                if let scanner = model.scanner { CameraPreview(session: scanner.session) }
            }
            .frame(height: 214)
            .clipShape(.rect(cornerRadius: 18, style: .continuous))
            Text(model.scanHint)
                .font(.system(size: 12.5))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .contentTransition(.opacity)
                .animation(.snappy, value: model.scanHint)
                .frame(minHeight: 32)
                .padding(.horizontal, 10)
            Button { model.finishScanning() } label: {
                Text("Done")
                    .font(.system(size: 13, weight: .medium))
                    .frame(maxWidth: .infinity)
                    .frame(height: 34)
                    .modifier(Inset(shape: Capsule()))
                    .contentShape(.capsule)
            }
            .buttonStyle(Springy())
        }
        .padding(.horizontal, 10)
        .padding(.bottom, 10)
    }
}

private struct AddMenu: View {
    var model: Model

    var body: some View {
        Menu {
            Button("Scan with Camera", systemImage: "camera") { model.startScanning() }
            Button("Paste QR Code or Key", systemImage: "doc.on.clipboard") { model.paste() }
            Button("Choose Image…", systemImage: "photo") { model.chooseImage() }
        } label: {
            Image(systemName: "plus")
                .font(.system(size: 15, weight: .medium))
                .frame(width: 28, height: 28)
                .contentShape(.circle)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Add accounts")
        .accessibilityLabel("Add accounts")
    }
}

private struct OptionsMenu: View {
    var model: Model
    @State private var atLogin = false

    var body: some View {
        Menu {
            Section("Open anywhere with ⌃⌥K") {
                Toggle("Open at Login", isOn: Binding(get: { atLogin }, set: setLogin))
            }
            Button("Quit Dozelock") { NSApp.terminate(nil) }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 14, weight: .semibold))
                .frame(width: 32, height: 32)
                .modifier(Inset(shape: Circle()))
                .contentShape(.circle)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel("Options")
        .onChange(of: model.isOpen, initial: true) { _, _ in atLogin = SMAppService.mainApp.status == .enabled }
    }

    private func setLogin(_ on: Bool) {
        do {
            on ? try SMAppService.mainApp.register() : try SMAppService.mainApp.unregister()
        } catch {
            model.show("Couldn’t change that. \(error.localizedDescription)", isError: true)
        }
        atLogin = SMAppService.mainApp.status == .enabled
    }
}
