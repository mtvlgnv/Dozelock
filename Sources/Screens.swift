// Everything the card can show besides the codes.
import SwiftUI

private struct Heading: View {
    var title: String
    var text: String

    var body: some View {
        VStack(spacing: 5) {
            Text(title).font(.system(size: 15, weight: .semibold))
            Text(text)
                .font(.system(size: 12.5))
                .foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 16)
    }
}

private struct MainButton: View {
    var title: String
    var symbol: String?
    var isWaiting = false
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if isWaiting {
                    ProgressView().controlSize(.small).tint(Color.onBrass)
                } else {
                    if let symbol { Image(systemName: symbol) }
                    Text(title)
                }
            }
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(Color.onBrass)
            .frame(maxWidth: .infinity)
            .frame(height: 34)
            .background(Color.brass, in: .capsule)
            .contentShape(.capsule)
        }
        .buttonStyle(Springy())
        .disabled(isWaiting)
        .accessibilityLabel(title)
    }
}

private struct SideButton: View {
    var title: String
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13, weight: .medium))
                .frame(maxWidth: .infinity)
                .frame(height: 34)
                .modifier(Inset(shape: Capsule()))
                .contentShape(.capsule)
        }
        .buttonStyle(Springy())
    }
}

private struct PasswordField: View {
    var title: String
    @Binding var text: String

    var body: some View {
        SecureField(title, text: $text)
            .textFieldStyle(.plain)
            .font(.system(size: 14))
            .padding(.horizontal, 14)
            .frame(height: 36)
            .modifier(Inset(shape: Capsule()))
    }
}

/// First run.
struct Welcome: View {
    var model: Model

    var body: some View {
        VStack(spacing: 14) {
            Heading(title: "Bring your codes over",
                    text: "On your phone, open Google Authenticator, then the menu › Transfer accounts › Export accounts.")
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

struct ScanView: View {
    var model: Model

    var body: some View {
        VStack(spacing: 10) {
            ZStack {
                Color.black.opacity(0.85)
                if let scanner = model.scanner { CameraPreview(session: scanner.session) }
                Corners()
                    .stroke(.white.opacity(0.9), style: .init(lineWidth: 3, lineCap: .round))
                    .shadow(color: .black.opacity(0.4), radius: 2)
                    .frame(width: 186, height: 186)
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
            HStack(spacing: 8) {
                SideButton(title: "Use a Picture…") { model.scanFromPicture() }
                SideButton(title: "Done") { model.finishScanning() }
            }
        }
        .padding(.horizontal, 10)
        .padding(.bottom, 10)
    }
}

/// Marks where to hold the code.
private struct Corners: Shape {
    func path(in box: CGRect) -> Path {
        let arm: CGFloat = 22, round: CGFloat = 14
        var path = Path()
        for (x, y, dx, dy) in [(box.minX, box.minY, 1.0, 1.0), (box.maxX, box.minY, -1, 1),
                               (box.maxX, box.maxY, -1, -1), (box.minX, box.maxY, 1, -1)] {
            path.move(to: CGPoint(x: x, y: y + dy * (round + arm)))
            path.addLine(to: CGPoint(x: x, y: y + dy * round))
            path.addQuadCurve(to: CGPoint(x: x + dx * round, y: y), control: CGPoint(x: x, y: y))
            path.addLine(to: CGPoint(x: x + dx * (round + arm), y: y))
        }
        return path
    }
}

struct LockedView: View {
    var model: Model

    var body: some View {
        MainButton(title: "Unlock", symbol: "lock.open.fill", isWaiting: model.isWaiting) { model.unlock() }
            .padding(.horizontal, 10)
            .padding(.bottom, 10)
    }
}

/// Shown once, when an earlier version of the app saved the accounts and macOS guards them.
struct MovingView: View {
    var model: Model

    var body: some View {
        VStack(spacing: 14) {
            Heading(title: "Your codes are moving",
                    text: "This version keeps them in a new place. macOS will ask for your Mac password once. Type it and press Allow.")
            MainButton(title: "Move My Codes", isWaiting: model.isWaiting) { model.moveCodes() }
        }
        .padding(.horizontal, 10)
        .padding(.bottom, 10)
    }
}

struct ShortcutView: View {
    var model: Model

    var body: some View {
        VStack(spacing: 14) {
            Heading(title: "Press a new shortcut", text: "Hold ⌃ or ⌘, then press another key.")
            Text(model.heldKeys.isEmpty ? model.shortcut.label : model.heldKeys + "…")
                .font(.system(size: 26, weight: .semibold, design: .rounded))
                .foregroundStyle(model.heldKeys.isEmpty ? .tertiary : .primary)
                .contentTransition(.numericText())
                .animation(.snappy(duration: 0.15), value: model.heldKeys)
                .frame(maxWidth: .infinity)
                .frame(height: 58)
                .modifier(Inset(shape: RoundedRectangle(cornerRadius: 18, style: .continuous)))
            HStack(spacing: 8) {
                if model.shortcut != .standard {
                    SideButton(title: "Use \(Shortcut.standard.label)") { model.use(.standard) }
                }
                SideButton(title: "Cancel") { model.goBack() }
            }
        }
        .padding(.horizontal, 10)
        .padding(.bottom, 10)
    }
}

struct BackupView: View {
    var model: Model
    @State private var password = ""
    @State private var again = ""
    @FocusState private var field: Int?

    var body: some View {
        VStack(spacing: 14) {
            Heading(title: "Back up your codes",
                    text: "They go into one encrypted file. Choose a password you’ll remember, because nobody can reset it.")
            VStack(spacing: 8) {
                PasswordField(title: "Password", text: $password).focused($field, equals: 1).onSubmit { field = 2 }
                PasswordField(title: "Password again", text: $again).focused($field, equals: 2).onSubmit(save)
            }
            HStack(spacing: 8) {
                SideButton(title: "Cancel") { model.goBack() }
                MainButton(title: "Save…", isWaiting: model.isWaiting, action: save)
            }
        }
        .padding(.horizontal, 10)
        .padding(.bottom, 10)
        .onAppear { field = 1 }
    }

    private func save() { model.saveBackup(password, again) }
}

struct RestoreView: View {
    var model: Model
    @State private var password = ""
    @FocusState private var isTyping: Bool

    var body: some View {
        VStack(spacing: 14) {
            Heading(title: "Restore your codes", text: "Type the backup’s password. Codes you already have stay as they are.")
            PasswordField(title: "Password", text: $password).focused($isTyping).onSubmit(restore)
            HStack(spacing: 8) {
                SideButton(title: "Cancel") { model.goBack() }
                MainButton(title: "Restore", isWaiting: model.isWaiting, action: restore)
            }
        }
        .padding(.horizontal, 10)
        .padding(.bottom, 10)
        .onAppear { isTyping = true }
    }

    private func restore() { Task { await model.restore(password) } }
}
