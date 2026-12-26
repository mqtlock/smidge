import AppKit
import Observation

/// The last ten copied texts. They stay until an eleventh pushes the oldest out. Memory only, never on disk.
@Observable final class Clipboard {
    static let shared = Clipboard()
    static let limit = 10
    private static let skipped: Set<NSPasteboard.PasteboardType> = [
        .init("org.nspasteboard.ConcealedType"), .init("org.nspasteboard.TransientType"),
        .init("com.agilebits.onepassword"), .init("de.petermaurer.TransientPasteboardType"), // older, pre-standard markers
    ]

    enum Access { case off, on, blocked }
    var access = Access.off
    var items: [String] = []

    @ObservationIgnored private let pasteboard: NSPasteboard
    @ObservationIgnored private var seen = -1
    @ObservationIgnored private var timer: Timer?

    init(pasteboard: NSPasteboard = .general) { self.pasteboard = pasteboard }

    /// Watching starts at launch only after the user has turned it on once.
    func resume() {
        if UserDefaults.standard.bool(forKey: "clipboard") { start() }
    }

    /// First use. Reading the clipboard is what makes macOS show its prompt.
    func turnOn() {
        UserDefaults.standard.set(true, forKey: "clipboard")
        start()
    }

    private func start() {
        check()
        guard timer == nil else { return }
        let timer = Timer(timeInterval: 0.6, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.check() } }
        timer.tolerance = 0.2
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    /// Costs one integer comparison unless something was copied.
    func check() {
        #if DEBUG
        if Demo.active { return }
        #endif
        guard pasteboard.changeCount != seen else { return }
        guard readable else { access = .blocked; return }
        seen = pasteboard.changeCount
        if Self.skipped.isDisjoint(with: pasteboard.types ?? []), let text = pasteboard.string(forType: .string) { insert(text) }
        access = readable ? .on : .blocked
    }

    /// In "ask" mode every read would show an alert, so Smidge waits for a lasting yes instead.
    private var readable: Bool { [.default, .alwaysAllow].contains(pasteboard.accessBehavior) }

    func insert(_ text: String) {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        items.removeAll { $0 == text }
        items.insert(text, at: 0)
        if items.count > Self.limit { items.removeLast() }
    }

    func copy(_ text: String) {
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        seen = pasteboard.changeCount
        insert(text)
    }

    func clear() { items = [] }
}
