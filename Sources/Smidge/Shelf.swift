import AppKit
import Observation
import QuickLookThumbnailing

@Observable final class Shelf {
    static let shared = Shelf()
    nonisolated static let screenshotLimit = 3
    nonisolated static let lifetime: TimeInterval = 5 * 60
    /// Holds only copies Smidge made itself, such as images dragged from a browser.
    static let temporaryFolder = FileManager.default.temporaryDirectory.appending(path: "SmidgeShelf", directoryHint: .isDirectory)

    struct Item: Identifiable, Equatable {
        let id = UUID()
        let url: URL
        /// Nil for a file the user chose to keep.
        var expires: Date?
        var isScreenshot = false
        var thumbnail: NSImage?
        var name: String { url.lastPathComponent }
    }

    private(set) var items: [Item] = []
    /// Files being made by a file action right now.
    private(set) var working = 0
    /// Set while a file is being dragged out, so it cannot expire under the pointer.
    @ObservationIgnored var draggingOut = false
    @ObservationIgnored private var expiry: Task<Void, Never>?

    init() { removeTemporaryFiles() }

    func add(_ urls: [URL], screenshots: Bool = false, now: Date = .now) {
        for url in urls {
            // Dropping the same file again just restarts its five minutes.
            let kept = items.contains { $0.url == url && $0.expires == nil }
            items.removeAll { $0.url == url }
            let item = Item(url: url, expires: kept ? nil : now + Self.lifetime, isScreenshot: screenshots)
            items.append(item)
            Task { await loadThumbnail(for: item) }
        }
        // A fourth screenshot replaces the oldest, unless the user kept it.
        let shots = items.filter { $0.isScreenshot && $0.expires != nil }
        items.removeAll { shots.dropLast(Self.screenshotLimit).contains($0) }
        scheduleExpiry()
    }

    func remove(_ item: Item) {
        items.removeAll { $0.id == item.id }
        discard(item)
        scheduleExpiry()
    }

    /// Puts the result on the shelf next to the original.
    func perform(_ action: FileAction, on item: Item) {
        working += 1
        Task {
            let source = item.url
            let result = await Task.detached { () -> URL? in
                guard let folder = try? await Shelf.makeTemporaryFolder() else { return nil }
                return try? action.run(source, in: folder)
            }.value
            working -= 1
            if let result { add([result]) } else { NSSound.beep() }
        }
    }

    /// Stops the countdown, or starts a fresh one.
    func toggleKept(_ item: Item, now: Date = .now) {
        guard let i = items.firstIndex(where: { $0.id == item.id }) else { return }
        items[i].expires = items[i].expires == nil ? now + Self.lifetime : nil
        scheduleExpiry()
    }

    func removeExpired(now: Date = .now) {
        guard !draggingOut else { return }
        let gone = items.filter { $0.expires.map { $0 <= now } ?? false }
        items.removeAll { gone.contains($0) }
        gone.forEach(discard)
    }

    func removeTemporaryFiles() { try? FileManager.default.removeItem(at: Self.temporaryFolder) }

    /// A fresh folder per drop, so names never collide.
    static func makeTemporaryFolder() throws -> URL {
        let folder = temporaryFolder.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    /// Deletes a file only when it is Smidge's own copy; originals are never touched.
    private func discard(_ item: Item) {
        guard item.url.path.hasPrefix(Self.temporaryFolder.path + "/") else { return }
        try? FileManager.default.removeItem(at: item.url)
    }

    private func scheduleExpiry() {
        expiry?.cancel()
        guard let next = items.compactMap(\.expires).min() else { return }
        expiry = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(next.timeIntervalSinceNow, 1)), clock: .continuous)
            guard !Task.isCancelled else { return }
            self?.removeExpired()
            self?.scheduleExpiry()
        }
    }

    private func loadThumbnail(for item: Item) async {
        let request = QLThumbnailGenerator.Request(fileAt: item.url, size: CGSize(width: 64, height: 64), scale: 2, representationTypes: .thumbnail)
        let image = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request).nsImage
        guard let i = items.firstIndex(where: { $0.id == item.id }) else { return }
        items[i].thumbnail = image ?? NSWorkspace.shared.icon(forFile: item.url.path)
    }
}

enum AirDrop {
    /// The AirDrop picker is a normal window, so this is the one action that brings Smidge forward.
    static func send(_ urls: [URL]) {
        let urls = urls.filter { FileManager.default.fileExists(atPath: $0.path) }
        guard !urls.isEmpty, let service = NSSharingService(named: .sendViaAirDrop) else { return }
        NSApp.activate()
        service.perform(withItems: urls)
    }
}
