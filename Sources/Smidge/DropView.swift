import AppKit

/// The panel's content view: receives drops, and reports pointer moves while the panel takes mouse events.
final class DropView: NSView {
    static let types: [NSPasteboard.PasteboardType] =
        [.fileURL, .png, .tiff] + NSFilePromiseReceiver.readableDraggedTypes.map { NSPasteboard.PasteboardType($0) }

    private weak var controller: NotchController?

    init(controller: NotchController) {
        self.controller = controller
        super.init(frame: .zero)
        registerForDraggedTypes(Self.types)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.activeAlways, .mouseMoved, .mouseEnteredAndExited, .inVisibleRect], owner: self))
    }
    required init?(coder: NSCoder) { fatalError() }

    override func mouseMoved(with event: NSEvent) { controller?.track(NSEvent.mouseLocation) }
    override func mouseEntered(with event: NSEvent) { controller?.track(NSEvent.mouseLocation) }
    override func mouseExited(with event: NSEvent) { controller?.track(NSEvent.mouseLocation) }

    // MARK: Drop target

    private func update(_ drag: NSDraggingInfo) -> NSDragOperation {
        guard let controller else { return [] }
        controller.track(NSEvent.mouseLocation, fileDrag: true)
        guard controller.state.expanded else { return .copy }
        if controller.state.section != .files { controller.state.section = .files }
        let zone = controller.dropZone(at: NSEvent.mouseLocation)
        // A shelf file dropped back on the shelf is a no-op, but it may go to AirDrop.
        let allowed = zone == .airDrop || !(drag.draggingSource is ShelfDragSource)
        controller.state.dropZone = allowed ? zone : nil
        return allowed ? .copy : []
    }
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { update(sender) }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { update(sender) }
    override func draggingExited(_ sender: NSDraggingInfo?) { controller?.state.dropZone = nil }
    override func draggingEnded(_ sender: NSDraggingInfo) { controller?.state.dropZone = nil }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let zone = controller?.dropZone(at: NSEvent.mouseLocation) ?? .shelf
        return Self.receive(sender.draggingPasteboard) { urls in
            zone == .airDrop ? AirDrop.send(urls) : Shelf.shared.add(urls)
        }
    }

    /// Files are used in place. Browser images arrive as promises or raw data and become Smidge's own copies.
    static func receive(_ pasteboard: NSPasteboard, then use: @escaping ([URL]) -> Void) -> Bool {
        if let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty {
            use(urls)
            return true
        }
        let imageData = NSImage(pasteboard: pasteboard)?.tiffRepresentation
        let promises = pasteboard.readObjects(forClasses: [NSFilePromiseReceiver.self]) as? [NSFilePromiseReceiver] ?? []
        guard !promises.isEmpty || imageData != nil, let folder = try? Shelf.makeTemporaryFolder() else { return false }

        Task {
            var urls: [URL] = []
            for promise in promises { if let url = await promisedFile(promise, in: folder) { urls.append(url) } }
            if urls.isEmpty, let imageData, let png = NSBitmapImageRep(data: imageData)?.representation(using: .png, properties: [:]) {
                let url = folder.appending(path: "Image.png")
                if (try? png.write(to: url)) != nil { urls = [url] }
            }
            if !urls.isEmpty { use(urls) }
        }
        return true
    }

    // shortcut: takes the first file of each promise; browsers and Mail send one per promise.
    private static func promisedFile(_ promise: NSFilePromiseReceiver, in folder: URL) async -> URL? {
        let (stream, continuation) = AsyncStream<URL?>.makeStream()
        promise.receivePromisedFiles(atDestination: folder, operationQueue: OperationQueue()) { @Sendable url, error in
            continuation.yield(error == nil ? url : nil)
            continuation.finish()
        }
        for await url in stream { return url }
        return nil
    }
}
