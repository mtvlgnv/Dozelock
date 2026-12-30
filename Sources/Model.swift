import AppKit
import SwiftUI

@MainActor @Observable
final class Model {
    struct Notice: Equatable { var text: String; var isError = false }
    enum Screen { case codes, scanning }

    private(set) var accounts: [Account] = []
    var isOpen = false
    var screen = Screen.codes
    /// The text field also writes back text that hasn't changed. That must not move the selection.
    var query = "" {
        didSet {
            guard query != oldValue else { return }
            selection = matches.first?.id
            if isOpen { reactToTyping() }
        }
    }
    var selection: Account.ID?
    var renaming: Account.ID?
    var deleting: Account.ID?
    var copied: Account.ID?
    var notice: Notice?
    var gaze = CGSize.zero
    /// The padlock's latest one-off move.
    private(set) var beat: Mascot.Beat?
    /// False until the panel has started opening, so the rows can follow it in one by one.
    var arrived = false
    /// True once the opening spring has come to rest.
    private(set) var settled = false
    private var settling: Task<Void, Never>?
    /// Left alone for a while.
    private(set) var isDrowsy = false
    var lastActivity = Date.now
    /// The one clock every code and the countdown follow. It only runs while the panel is open.
    private(set) var now = Date.now
    private var ticker: Task<Void, Never>?
    /// Rises after an import so the padlock can celebrate.
    var cheering = false
    var scanHint = Model.firstHint
    var scanner: CameraScanner?
    /// True while a file dialog is up, so the panel stays put.
    var holdOpen = false
    var closePanel: () -> Void = {}

    /// Films and tests can shift this to reach a moment without waiting for it.
    var clock: () -> Date = { .now }
    /// Codes are copied to, and pasted from, here.
    var clipboard = NSPasteboard.general
    private let demo: Bool
    /// Set when the keychain couldn't be read. Saving then would wipe what is stored.
    private var loadFailed = false
    private var noticeTask: Task<Void, Never>?
    private var clipboardTask: Task<Void, Never>?
    private var copyTask: Task<Void, Never>?
    private var ignoreHoverUntil = Date.distantPast
    private var seenPayloads: Set<String> = []
    private var batchParts: [Int: Set<Int>] = [:]

    static let firstHint = "Hold your phone’s QR code up to the camera"

    /// Pass accounts to run on made-up data. Nothing then touches the keychain.
    init(demo: [Account]?) {
        self.demo = demo != nil
        if let demo {
            accounts = demo
        } else {
            load()
        }
        selection = accounts.first?.id
    }

    var matches: [Account] {
        let words = query.lowercased().split(separator: " ")
        guard !words.isEmpty else { return accounts }
        return accounts.filter { account in
            let text = "\(account.issuer) \(account.name)".lowercased()
            return words.allSatisfy { text.contains($0) }
        }
    }

    var selected: Account? { matches.first { $0.id == selection } ?? matches.first }

    var mood: Mascot.Mood {
        if copied != nil || cheering { return .happy }
        if notice?.isError == true || (!query.isEmpty && matches.isEmpty) { return .puzzled }
        if isDrowsy { return .sleepy }
        if let secondsLeft, secondsLeft <= 5, screen == .codes { return .alarmed }
        return .calm
    }

    /// For the selected code. Keeps counting when a search finds nothing.
    var secondsLeft: Int? { (selected ?? accounts.first)?.secondsLeft(at: now) }

    // MARK: The padlock

    func play(_ move: Mascot.Move) {
        beat = .init(move: move, count: (beat?.count ?? 0) + 1)
    }

    func poke() {
        stir()
        cheer(with: .poke)
    }

    /// Call on any sign of life.
    func stir() {
        lastActivity = clock()
        guard isDrowsy else { return }
        withAnimation(.spring(duration: 0.3, bounce: 0.4)) { isDrowsy = false }
        play(.perk)
    }

    private func reactToTyping() {
        stir()
        play(matches.isEmpty ? .shake : .nod)
        // Glance down at the search field and follow the text along.
        let along = min(CGFloat(query.count) / 14, 1)
        withAnimation(.spring(duration: 0.25, bounce: 0.2)) { gaze = CGSize(width: along * 1.1 - 0.6, height: 1) }
    }

    // MARK: Opening and closing

    func willOpen(midway: Bool) {
        copyTask?.cancel()
        if loadFailed { load() }
        startClock(midway: midway)
        withTransaction(\.disablesAnimations, true) { settled = false }
        settling?.cancel()
        settling = Task {
            try? await Task.sleep(for: .milliseconds(700))
            if !Task.isCancelled { withTransaction(\.disablesAnimations, true) { settled = true } }
        }
        query = ""
        copied = nil
        renaming = nil
        deleting = nil
        screen = .codes
        selection = accounts.first?.id
    }

    func didClose() {
        ticker?.cancel()
        settling?.cancel()
        stopScanning()
        notice = loadFailed ? notice : nil
        query = ""
    }

    private func startClock(midway: Bool) {
        // Jump to the present without animating, so the codes are right from the first frame.
        withTransaction(\.disablesAnimations, true) {
            now = clock()
            if !midway { arrived = false }
            isDrowsy = false
        }
        lastActivity = clock()
        ticker?.cancel()
        ticker = Task { [weak self] in
            while true {
                // Wake just after each whole second.
                let past = Date.now.timeIntervalSince1970.truncatingRemainder(dividingBy: 1)
                try? await Task.sleep(for: .seconds(1.005 - past))
                guard !Task.isCancelled, let self else { return }
                tick(clock())
            }
        }
    }

    func tick(_ date: Date = .now) {
        let before = secondsLeft ?? 0
        now = date
        if let secondsLeft, secondsLeft > before, copied == nil, !isDrowsy { play(.nod) }
        if !isDrowsy, date.timeIntervalSince(lastActivity) > 20, screen == .codes {
            withAnimation(.easeInOut(duration: 0.8)) { isDrowsy = true }
        }
    }

    // MARK: Selection

    func moveSelection(_ step: Int) {
        let list = matches
        guard !list.isEmpty else { return }
        let index = list.firstIndex { $0.id == selection } ?? 0
        ignoreHoverUntil = .now + 0.35
        stir()
        selection = list[min(max(index + step, 0), list.count - 1)].id
    }

    /// Scrolling with the arrow keys slides rows under a resting pointer. Don't let that steal the selection.
    func hover(_ id: Account.ID) {
        if Date.now > ignoreHoverUntil, deleting == nil, renaming == nil { selection = id }
    }

    // MARK: Copying

    func copy(_ account: Account) {
        guard copied == nil else { return }
        selection = account.id
        let board = clipboard
        // Stay on this Mac: no Universal Clipboard, and clipboard managers are asked not to keep it.
        board.prepareForNewContents(with: .currentHostOnly)
        let item = NSPasteboardItem()
        item.setString(account.code(at: clock()), forType: .string)
        item.setString("", forType: .init("org.nspasteboard.ConcealedType"))
        board.writeObjects([item])

        let change = board.changeCount
        clipboardTask?.cancel()
        clipboardTask = Task {
            try? await Task.sleep(for: .seconds(60))
            if !Task.isCancelled, board.changeCount == change { board.clearContents() }
        }
        withAnimation(.spring(duration: 0.35, bounce: 0.4)) { copied = account.id }
        play(.hop)
        copyTask = Task {
            try? await Task.sleep(for: .milliseconds(850))
            if !Task.isCancelled { closePanel() }
        }
    }

    // MARK: Editing

    func rename(_ id: Account.ID, to title: String) {
        renaming = nil
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, let index = accounts.firstIndex(where: { $0.id == id }) else { return }
        change { $0[index].issuer.isEmpty ? ($0[index].name = title) : ($0[index].issuer = title) }
    }

    func delete(_ id: Account.ID) {
        deleting = nil
        change { $0.removeAll { $0.id == id } }
        selection = matches.first?.id
    }

    // MARK: Adding accounts

    func paste() {
        let board = clipboard
        if let text = board.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty {
            if text.lowercased().hasPrefix("otpauth") { return add([text]) }
            if let account = Importer.setupKey(text) {
                if add(ImportResult(accounts: [account])) > 0 { renaming = account.id }
                return
            }
        }
        if let image = NSImage(pasteboard: board) { return add(image) }
        show("Copy a QR code image, otpauth link or setup key first, then paste.", isError: true)
    }

    /// Whether ⌘V should add an account instead of pasting into the search field.
    var clipboardHoldsAccount: Bool {
        let board = clipboard
        if let text = board.string(forType: .string) {
            return text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().hasPrefix("otpauth")
        }
        return NSImage.canInit(with: board)
    }

    func chooseImage() {
        let dialog = NSOpenPanel()
        dialog.allowedContentTypes = [.image]
        dialog.message = "Choose a picture of your export QR code"
        dialog.level = .popUpMenu
        holdOpen = true
        NSApp.activate()
        dialog.begin { [self] response in
            holdOpen = false
            guard response == .OK, let url = dialog.url else { return }
            guard let image = NSImage(contentsOf: url) else {
                return show("That image couldn’t be opened.", isError: true)
            }
            add(image)
        }
    }

    private func add(_ image: NSImage) {
        guard let picture = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            return show("That image couldn’t be opened.", isError: true)
        }
        let payloads = QR.read(picture)
        payloads.isEmpty ? show("No QR code found in that image.", isError: true) : add(payloads)
    }

    private func add(_ payloads: [String]) {
        for payload in payloads {
            do { add(try Importer.parse(payload)) } catch { show(error.localizedDescription, isError: true) }
        }
    }

    @discardableResult
    private func add(_ result: ImportResult) -> Int {
        var fresh: [Account] = []
        for account in result.accounts where !(accounts + fresh).contains(where: { $0.isSameLogin(as: account) }) {
            fresh.append(account)
        }
        if !fresh.isEmpty {
            guard change({ $0 += fresh }) else { return 0 }
            selection = fresh[0].id
            cheer()
        }
        var parts = [fresh.isEmpty ? "Already here, nothing new to add." : "Added \(fresh.count) account\(fresh.count == 1 ? "" : "s")."]
        if result.skipped > 0 { parts.append("Skipped \(result.skipped) counter-based.") }
        if let batch = result.batch {
            batchParts[batch.id, default: []].insert(batch.index)
            let left = batch.size - batchParts[batch.id]!.count
            if left > 0 { parts.append("\(left) more QR code\(left == 1 ? "" : "s") to go.") }
            if left > 0, screen == .scanning {
                scanHint = "Got \(batch.size - left) of \(batch.size). Show the next QR code"
                return fresh.count
            }
        }
        if screen == .scanning { finishScanning() }
        show(parts.joined(separator: " "))
        return fresh.count
    }

    // MARK: Camera

    func startScanning() {
        seenPayloads = []
        scanHint = Self.firstHint
        notice = nil
        let scanner = CameraScanner { [weak self] in self?.scanned($0) }
        self.scanner = scanner
        withAnimation(.spring(duration: 0.45, bounce: 0.18)) { screen = .scanning }
        Task {
            do {
                try await scanner.start()
                // Closed while the permission dialog was up.
                if self.scanner !== scanner { scanner.stop() }
            } catch {
                guard self.scanner === scanner else { return }
                finishScanning()
                show(error.localizedDescription, isError: true)
            }
        }
    }

    func finishScanning() {
        stopScanning()
        withAnimation(.spring(duration: 0.45, bounce: 0.18)) { screen = .codes }
    }

    private func stopScanning() {
        scanner?.stop()
        scanner = nil
    }

    private func scanned(_ payload: String) {
        guard screen == .scanning, seenPayloads.insert(payload).inserted else { return }
        do { add(try Importer.parse(payload)) } catch { scanHint = error.localizedDescription }
    }

    // MARK: Messages

    func show(_ text: String, isError: Bool = false) {
        noticeTask?.cancel()
        if isError { play(.shake) }
        withAnimation(.snappy) { notice = Notice(text: text, isError: isError) }
        noticeTask = Task {
            try? await Task.sleep(for: .seconds(isError ? 7 : 4))
            if !Task.isCancelled, !loadFailed { withAnimation(.snappy) { notice = nil } }
        }
    }

    private func cheer(with move: Mascot.Move = .hop) {
        play(move)
        withAnimation(.spring(duration: 0.35, bounce: 0.4)) { cheering = true }
        Task {
            try? await Task.sleep(for: .seconds(1.4))
            withAnimation(.spring(duration: 0.35, bounce: 0.3)) { cheering = false }
        }
    }

    // MARK: Storage

    private func load() {
        do {
            accounts = try Vault.load()
            loadFailed = false
            notice = nil
        } catch {
            loadFailed = true
            notice = Notice(text: "Couldn’t open your saved codes. \(error.localizedDescription)", isError: true)
        }
    }

    /// Saves first and only then updates the list, so what you see is what is stored.
    @discardableResult
    private func change(_ edit: (inout [Account]) -> Void) -> Bool {
        var next = accounts
        edit(&next)
        do {
            if loadFailed { throw Vault.Failure(status: errSecNotAvailable) }
            if !demo { try Vault.save(next) }
        } catch {
            show("Couldn’t save. \(error.localizedDescription)", isError: true)
            return false
        }
        withAnimation(.spring(duration: 0.4, bounce: 0.2)) { accounts = next }
        return true
    }

    /// Made-up accounts for `Dozelock --demo`.
    static let samples: [Account] = [
        ("Google", "alex@example.com"), ("GitHub", "alex-dev"), ("Stripe", "alex@example.com"),
        ("Cloudflare", "alex@example.com"), ("Discord", "alex#0042"), ("Notion", "team@example.com"),
        ("Figma", "alex@example.com"), ("Amazon Web Services", "root-account-example"),
    ].map { Account(issuer: $0.0, name: $0.1, secret: Data("demo \($0.0)".utf8)) }
}
