import AppKit
import SwiftUI
import UniformTypeIdentifiers

extension UTType {
    static let dozelockBackup = UTType(exportedAs: "com.matveiloginov.dozelock.backup", conformingTo: .data)
}

@MainActor @Observable
final class Model {
    struct Notice: Equatable { var text: String; var isError = false }
    enum Screen { case codes, scanning, locked, moving, shortcut, backup, restore }

    private(set) var accounts: [Account] = [] { didSet { findLogos() } }
    private(set) var pictures: [Account.ID: Picture] = [:]
    /// Brand logos by title, for codes without a picture. Empty in builds that carry none.
    private(set) var logos: [String: Logo] = [:]
    private var logoTitles: Set<String> = []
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
    /// A lucky code has just come up.
    private(set) var isPartying = false
    private var partyTask: Task<Void, Never>?
    /// The last period each account had its party in, so a code only ever gets one.
    private var celebrated: [Account.ID: Int] = [:]
    /// A code is on its way out of the list.
    private(set) var isDragging = false
    /// The code went out by dragging, not over the clipboard.
    private(set) var wasDropped = false
    var scanHint = Model.firstHint
    var scanner: CameraScanner?
    /// True while a file dialog is up, so the panel stays put.
    var holdOpen = false
    /// True while the padlock is asking who is there or working on something slow.
    private(set) var isWaiting = false
    var closePanel: () -> Void = {}
    /// Typing should come here again after a dialog.
    var takeKeyboard: () -> Void = {}

    /// Whether codes stay hidden until Touch ID or the Mac's password.
    private(set) var isLockOn = false
    var doorman: Doorman = SystemDoorman()
    private var unlockedUntil = Date.distantPast

    private(set) var shortcut = Shortcut.saved
    /// The modifiers held down while a new shortcut is being chosen.
    private(set) var heldKeys = ""
    /// Puts a shortcut into use, or none while a new one is being chosen. False when it can't be used.
    var useShortcut: (Shortcut?) -> Bool = { _ in true }

    /// The backup file waiting for its password.
    private var backupFile: Data?

    /// Films and tests can shift this to reach a moment without waiting for it.
    var clock: () -> Date = { .now }
    /// Codes are copied to, and pasted from, here.
    var clipboard = NSPasteboard.general
    private let demo: Bool
    private let folder: PictureFolder
    /// Set when the keychain couldn't be read. Saving then would wipe what is stored.
    private var loadFailed = false
    /// Set when the accounts are still where an earlier version kept them, and macOS wants to ask first.
    private var needsMove = false
    private var noticeTask: Task<Void, Never>?
    private var copyTask: Task<Void, Never>?
    private var ignoreHoverUntil = Date.distantPast
    private var seenPayloads: Set<String> = []
    private var batchParts: [Int: Set<Int>] = [:]
    private var hintTask: Task<Void, Never>?

    static let firstHint = "Fill the square with your phone’s QR code"
    /// What helps when nothing has been read yet, and after how many seconds to say it.
    static let laterHints: [(after: Double, text: String)] = [
        (5, "Turn your phone’s brightness down, and tilt away any glare"),
        (7, "Still nothing? Export two or three accounts at a time, so the squares get bigger"),
    ]

    /// Pass accounts to run on made-up data. Nothing then touches the keychain or the disk.
    init(demo: [Account]?, folder: PictureFolder = .standard) {
        self.demo = demo != nil
        self.folder = demo == nil ? folder : PictureFolder(url: nil)
        if let demo {
            accounts = demo
        } else {
            load()
        }
        selection = accounts.first?.id
        findLogos()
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
        if copied != nil { return .happy }
        if isPartying { return .party }
        if cheering { return .happy }
        if notice?.isError == true || (!query.isEmpty && matches.isEmpty) { return .puzzled }
        if isDrowsy || (screen == .locked && !isWaiting) { return .sleepy }
        if let secondsLeft, secondsLeft <= 5, screen == .codes { return .alarmed }
        return .calm
    }

    /// Whether the codes may be used right now.
    var isReady: Bool { screen != .locked && screen != .moving }

    /// While something is half done, clicks elsewhere shouldn't throw it away.
    var isBusy: Bool { holdOpen || isDragging || [.scanning, .backup, .restore].contains(screen) }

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
        endChoosingShortcut()
        startClock(midway: midway)
        withTransaction(\.disablesAnimations, true) { settled = false }
        settling?.cancel()
        settling = Task {
            try? await Task.sleep(for: .milliseconds(700))
            if !Task.isCancelled { withTransaction(\.disablesAnimations, true) { settled = true } }
        }
        query = ""
        copied = nil
        isDragging = false
        endParty()
        renaming = nil
        deleting = nil
        backupFile = nil
        screen = needsMove ? .moving : isLockOn && clock() > unlockedUntil && !accounts.isEmpty ? .locked : .codes
        selection = accounts.first?.id
    }

    func didClose() {
        ticker?.cancel()
        settling?.cancel()
        stopScanning()
        endChoosingShortcut()
        endParty()
        isDragging = false
        backupFile = nil
        if isWaiting { doorman.giveUp() }
        // Coming straight back for another code shouldn't mean unlocking again.
        if isReady { unlockedUntil = clock() + 60 }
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
        if !celebrateLuck(), let secondsLeft, secondsLeft > before, copied == nil, !isDrowsy { play(.nod) }
        if !isDrowsy, date.timeIntervalSince(lastActivity) > 20, screen == .codes {
            withAnimation(.easeInOut(duration: 0.8)) { isDrowsy = true }
        }
        if isLockOn, isReady, !isBusy, date.timeIntervalSince(lastActivity) > 120 { lockNow() }
    }

    // MARK: Lucky codes

    /// Throws a party if a lucky code has come up. It is no sign of life, so it never keeps the codes unlocked.
    private func celebrateLuck() -> Bool {
        guard screen == .codes, settled, copied == nil, renaming == nil, deleting == nil, notice?.isError != true else { return false }
        func period(_ account: Account) -> Int { Int(now.timeIntervalSince1970) / account.period }
        // Too late in the last seconds: the countdown matters more then.
        let lucky = matches.filter { $0.secondsLeft(at: now) > 5 && celebrated[$0.id] != period($0) && isLucky($0.code(at: now)) }
        guard !lucky.isEmpty else { return false }
        for account in lucky { celebrated[account.id] = period(account) }
        // Set plainly, and animated by the views. Starting an animation here would redraw them halfway through
        // this change, and they'd miss the party until the next second.
        play(.party)
        isPartying = true
        partyTask?.cancel()
        partyTask = Task {
            try? await Task.sleep(for: .seconds(2.8))
            if !Task.isCancelled { isPartying = false }
        }
        return true
    }

    private func endParty() {
        partyTask?.cancel()
        isPartying = false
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

        forget(board)
        wave(off: account.id, dropped: false)
    }

    /// Wipes a pasteboard after a minute, unless something else is on it by then.
    private func forget(_ board: NSPasteboard) {
        let change = board.changeCount
        Task {
            try? await Task.sleep(for: .seconds(60))
            if board.changeCount == change { board.clearContents() }
        }
    }

    /// The code is out, so the panel has done its job.
    private func wave(off id: Account.ID, dropped: Bool) {
        wasDropped = dropped
        withAnimation(.spring(duration: 0.35, bounce: 0.4)) { copied = id }
        play(.hop)
        copyTask = Task {
            try? await Task.sleep(for: .milliseconds(850))
            if !Task.isCancelled { closePanel() }
        }
    }

    // MARK: Dragging

    /// A code pulled out of the list travels on the drag's own pasteboard. The clipboard is left alone.
    func drag(_ account: Account, _ phase: DragSession.Phase) {
        switch phase {
        case .initial, .active:
            guard !isDragging else { return }
            isDragging = true
            selection = account.id
            stir()
            play(.perk)
        case .ended(let operation):
            guard isDragging else { return }
            isDragging = false
            stir()
            forget(NSPasteboard(name: .drag))
            if operation != .cancel, operation != .forbidden, copied == nil { wave(off: account.id, dropped: true) }
        default: break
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
        if change({ $0.removeAll { $0.id == id } }) { setPicture(nil, for: id) }
        selection = matches.first?.id
    }

    // MARK: Pictures

    var clipboardHoldsPicture: Bool { NSImage.canInit(with: clipboard) }

    func choosePicture(for id: Account.ID) {
        askForFile("Choose a picture for this code", types: [.image]) { [self] url in
            guard let image = NSImage(contentsOf: url) else { return show("That picture couldn’t be opened.", isError: true) }
            usePicture(image, for: id)
        }
    }

    func pastePicture(for id: Account.ID) {
        guard let image = NSImage(pasteboard: clipboard) else { return show("Copy a picture first, then paste.", isError: true) }
        usePicture(image, for: id)
    }

    func usePicture(_ image: NSImage, for id: Account.ID) {
        guard let picture = Picture(shrinking: image) else { return show("That picture couldn’t be used.", isError: true) }
        renaming = nil
        selection = id
        if setPicture(picture, for: id) { cheer() }
    }

    @discardableResult
    func setPicture(_ picture: Picture?, for id: Account.ID) -> Bool {
        do { try folder.save(picture, for: id) } catch {
            show("Couldn’t save the picture. \(error.localizedDescription)", isError: true)
            return false
        }
        withAnimation(.spring(duration: 0.4, bounce: 0.45)) { pictures[id] = picture }
        return true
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
        askForFile("Choose a picture of your export QR code", types: [.image]) { [self] url in
            guard let image = NSImage(contentsOf: url) else { return show("That image couldn’t be opened.", isError: true) }
            add(image)
        }
    }

    private func askForFile(_ message: String, types: [UTType], then use: @escaping (URL) -> Void) {
        let dialog = NSOpenPanel()
        dialog.allowedContentTypes = types
        dialog.message = message
        dialog.level = .popUpMenu
        holdOpen = true
        NSApp.activate()
        dialog.begin { [self] response in
            holdOpen = false
            takeKeyboard()
            if response == .OK, let url = dialog.url { use(url) }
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
                hint("Got \(batch.size - left) of \(batch.size). Show the next QR code")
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
        notice = nil
        hint(Self.firstHint)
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
        hintTask?.cancel()
        scanner?.stop()
        scanner = nil
    }

    func scanFromPicture() {
        finishScanning()
        chooseImage()
    }

    /// Says this, then offers more help the longer nothing is read.
    private func hint(_ text: String) {
        scanHint = text
        hintTask?.cancel()
        hintTask = Task {
            for later in Self.laterHints {
                try? await Task.sleep(for: .seconds(later.after))
                if Task.isCancelled { return }
                scanHint = later.text
            }
        }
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

    // MARK: Logos

    private func findLogos() {
        let titles = Set(accounts.map(\.title)), url = LogoPack.url
        guard url != nil, titles != logoTitles else { return }
        logoTitles = titles
        Task {
            let found = await Task.detached(priority: .userInitiated) { LogoPack.logos(for: titles, in: url) }.value
            guard titles == logoTitles else { return }
            withAnimation(.spring(duration: 0.4, bounce: 0.3)) { logos = found }
        }
    }

    // MARK: Storage

    private func load() {
        accept(Result { try Vault.load() })
    }

    private func accept(_ result: Result<Saved, Error>) {
        do {
            let saved = try result.get()
            accounts = saved.accounts
            isLockOn = saved.isLocked
            for account in accounts { pictures[account.id] = folder.load(account.id) }
            loadFailed = false
            needsMove = false
            notice = nil
        } catch Vault.Failure.needsPermission {
            loadFailed = true
            needsMove = true
            notice = nil
        } catch {
            loadFailed = true
            notice = Notice(text: "Couldn’t open your saved codes. \(error.localizedDescription)", isError: true)
        }
    }

    /// Fetches accounts saved by an earlier version. macOS asks for the Mac's password first.
    func moveCodes() {
        guard !isWaiting else { return }
        isWaiting = true
        holdOpen = true
        Task {
            // The keychain waits for the answer, so keep that off the main thread.
            let result = await Task.detached { Result { try Vault.load(asking: true) } }.value
            isWaiting = false
            holdOpen = false
            accept(result)
            takeKeyboard()
            if needsMove { return show("Nothing was moved. Your codes are still safe where they were.", isError: true) }
            selection = accounts.first?.id
            withAnimation(.spring(duration: 0.45, bounce: 0.18)) { screen = .codes }
            if !loadFailed { cheer() }
        }
    }

    /// Saves first and only then updates the list, so what you see is what is stored.
    @discardableResult
    private func change(_ edit: (inout [Account]) -> Void) -> Bool {
        var next = accounts
        edit(&next)
        do {
            try store(Saved(accounts: next, isLocked: isLockOn))
        } catch {
            show("Couldn’t save. \(error.localizedDescription)", isError: true)
            return false
        }
        withAnimation(.spring(duration: 0.4, bounce: 0.2)) { accounts = next }
        return true
    }

    private func store(_ saved: Saved) throws {
        if loadFailed { throw Vault.Failure.keychain(errSecNotAvailable) }
        if !demo { try Vault.save(saved) }
    }

    // MARK: Lock

    /// Turning it off takes the same proof as getting in.
    func setLock(_ on: Bool) {
        guard on != isLockOn else { return }
        guard doorman.method != nil else {
            return show("Set a password for this Mac first, in System Settings › Users & Groups.", isError: true)
        }
        ask(to: on ? "lock your codes" : "stop locking your codes") { [self] in
            do {
                try store(Saved(accounts: accounts, isLocked: on))
                isLockOn = on
                show(on ? "Locked from now on. It stays open for a minute after you use it." : "No longer locked.")
                if on { cheer(with: .nod) }
            } catch { show("Couldn’t change that. \(error.localizedDescription)", isError: true) }
        }
    }

    func unlock() {
        guard screen == .locked else { return }
        ask(to: "show your codes") { [self] in
            guard screen == .locked else { return }
            withAnimation(.spring(duration: 0.45, bounce: 0.18)) { screen = .codes }
            cheer()
        }
    }

    /// For when the Mac is left alone or its screen locks.
    func lockNow() {
        guard isLockOn else { return }
        if isOpen {
            if isReady { screen = .locked }
            closePanel()
        }
        unlockedUntil = .distantPast
    }

    private func ask(to reason: String, then proceed: @escaping () -> Void) {
        guard !isWaiting else { return }
        isWaiting = true
        holdOpen = true
        Task {
            let isOwner = await doorman.ask(to: reason)
            isWaiting = false
            holdOpen = false
            takeKeyboard()
            stir()
            if isOwner { proceed() }
        }
    }

    // MARK: Shortcut

    func chooseShortcut() {
        notice = nil
        heldKeys = ""
        _ = useShortcut(nil)
        go(to: .shortcut)
    }

    func hold(_ modifiers: UInt32) { heldKeys = Shortcut.symbols(modifiers) }

    func use(_ new: Shortcut) {
        guard new.isSafe else { return show("Add ⌃ or ⌘, so it doesn’t get in the way of typing.", isError: true) }
        guard !new.isTakenBySystem, useShortcut(new) else { return show("\(new.label) is already taken. Try another one.", isError: true) }
        shortcut = new
        if !demo { Shortcut.saved = new }
        go(to: .codes)
        show("\(new.label) opens Dozelock from now on.")
        cheer(with: .nod)
    }

    private func endChoosingShortcut() {
        heldKeys = ""
        // The old one was switched off while waiting for a new one.
        if screen == .shortcut { _ = useShortcut(shortcut) }
    }

    /// Leaves a half-finished screen.
    func goBack() {
        endChoosingShortcut()
        backupFile = nil
        go(to: .codes)
    }

    private func go(to next: Screen) {
        withAnimation(.spring(duration: 0.45, bounce: 0.18)) { screen = next }
    }

    // MARK: Backup

    func startBackup() {
        notice = nil
        go(to: .backup)
    }

    /// Returns what is wrong with the passwords, if anything.
    static func complaint(_ password: String, _ again: String) -> String? {
        if password.count < Backup.shortestPassword { return "Use at least \(Backup.shortestPassword) characters." }
        return password == again ? nil : "The passwords don’t match."
    }

    func sealBackup(_ password: String) async throws -> Data {
        let contents = Backup.Contents(accounts: accounts, pictures: Dictionary(uniqueKeysWithValues: accounts.compactMap { account in
            pictures[account.id].map { (account.id.uuidString, $0.data) }
        }))
        return try await Task.detached { try Backup.seal(contents, password: password) }.value
    }

    func saveBackup(_ password: String, _ again: String) {
        guard !isWaiting else { return }
        if let complaint = Self.complaint(password, again) { return show(complaint, isError: true) }
        isWaiting = true
        Task {
            defer { isWaiting = false }
            do {
                let data = try await sealBackup(password)
                let dialog = NSSavePanel()
                dialog.allowedContentTypes = [.dozelockBackup]
                dialog.nameFieldStringValue = "Dozelock \(Date.now.formatted(.iso8601.year().month().day()))"
                dialog.level = .popUpMenu
                holdOpen = true
                NSApp.activate()
                let response = await dialog.begin()
                holdOpen = false
                takeKeyboard()
                guard response == .OK, let url = dialog.url else { return }
                try data.write(to: url, options: .atomic)
                go(to: .codes)
                show("Backed up \(accounts.count) account\(accounts.count == 1 ? "" : "s"). Keep the password safe.")
                cheer()
            } catch { show("Couldn’t save the backup. \(error.localizedDescription)", isError: true) }
        }
    }

    func chooseBackup() {
        askForFile("Choose a Dozelock backup", types: [.dozelockBackup]) { [self] url in
            do { try openBackup(Data(contentsOf: url)) } catch { show(error.localizedDescription, isError: true) }
        }
    }

    func openBackup(_ data: Data) throws {
        try Backup.isBackup(data)
        backupFile = data
        notice = nil
        go(to: .restore)
    }

    func restore(_ password: String) async {
        guard let backupFile, !isWaiting else { return }
        isWaiting = true
        let result = await Task.detached { Result { try Backup.open(backupFile, password: password) } }.value
        isWaiting = false
        guard screen == .restore else { return }
        switch result {
        case .failure(let error): show(error.localizedDescription, isError: true)
        case .success(let contents):
            self.backupFile = nil
            go(to: .codes)
            merge(contents)
        }
    }

    /// Adds what is missing and leaves everything already here alone.
    private func merge(_ contents: Backup.Contents) {
        var restored = contents.accounts
        // An id already in use here belongs to another account.
        for index in restored.indices where accounts.contains(where: { $0.id == restored[index].id && !$0.isSameLogin(as: restored[index]) }) {
            restored[index].id = UUID()
        }
        add(ImportResult(accounts: restored))
        for (old, new) in zip(contents.accounts, restored) {
            guard let data = contents.pictures[old.id.uuidString], let picture = Picture(data: data),
                  let account = accounts.first(where: { $0.isSameLogin(as: new) }), pictures[account.id] == nil else { continue }
            setPicture(picture, for: account.id)
        }
    }

    /// Made-up accounts for `Dozelock --demo`.
    static let samples: [Account] = [
        ("Google", "alex@example.com"), ("GitHub", "alex-dev"), ("Stripe", "alex@example.com"),
        ("Cloudflare", "alex@example.com"), ("Discord", "alex#0042"), ("Notion", "team@example.com"),
        ("Figma", "alex@example.com"), ("Amazon Web Services", "root-account-example"),
    ].map { Account(issuer: $0.0, name: $0.1, secret: Data("demo \($0.0)".utf8)) }
}
