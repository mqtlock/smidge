import AppKit
import ImageIO
import UniformTypeIdentifiers

/// Makes a new file from one on the shelf. The source is only ever read.
nonisolated enum FileAction: Sendable {
    case zip, jpeg, shrink

    static func available(for url: URL) -> [FileAction] {
        let type = UTType(filenameExtension: url.pathExtension)
        guard type?.conforms(to: .image) == true else { return [.zip] }
        return type?.conforms(to: .jpeg) == true ? [.zip, .shrink] : [.zip, .jpeg, .shrink]
    }

    var title: String {
        switch self {
        case .zip: "Compress to ZIP"
        case .jpeg: "Convert to JPG"
        case .shrink: "Make Smaller"
        }
    }

    struct Failure: Error {}

    /// Blocking: call off the main actor.
    func run(_ source: URL, in folder: URL) throws -> URL {
        let name = source.deletingPathExtension().lastPathComponent
        switch self {
        case .zip:
            let result = folder.appending(path: name + ".zip"), ditto = Process()
            ditto.executableURL = URL(filePath: "/usr/bin/ditto")
            ditto.arguments = ["-c", "-k", "--sequesterRsrc", "--keepParent", source.path, result.path]
            try ditto.run()
            ditto.waitUntilExit()
            guard ditto.terminationStatus == 0 else { throw Failure() }
            return result
        case .jpeg:
            let result = folder.appending(path: name + ".jpg")
            try writeJPEG(source, to: result, longestSide: nil, quality: 0.92)
            return result
        case .shrink:
            let result = folder.appending(path: name + " small.jpg")
            func size(_ url: URL) throws -> Int { try FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int ?? 0 }
            for (side, quality) in [(2048, 0.7), (1600, 0.5)] {
                try writeJPEG(source, to: result, longestSide: side, quality: quality)
                if try size(result) < size(source) { return result }
            }
            throw Failure() // Already about as small as it gets.
        }
    }

    private func writeJPEG(_ source: URL, to result: URL, longestSide: Int?, quality: Double) throws {
        guard let input = CGImageSourceCreateWithURL(source as CFURL, nil),
              let info = CGImageSourceCopyPropertiesAtIndex(input, 0, nil) as? [CFString: Any],
              let w = info[kCGImagePropertyPixelWidth] as? Int, let h = info[kCGImagePropertyPixelHeight] as? Int,
              // The "thumbnail" is the image turned upright, at any size up to the original.
              let image = CGImageSourceCreateThumbnailAtIndex(input, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                  kCGImageSourceThumbnailMaxPixelSize: min(longestSide ?? .max, max(w, h))] as CFDictionary),
              let context = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: image.colorSpace.flatMap { $0.model == .rgb && $0.supportsOutput ? $0 : nil } ?? CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue),
              let output = CGImageDestinationCreateWithURL(result as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else { throw Failure() }
        // JPG has no transparency; white is a better backdrop than the default black.
        let bounds = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(bounds)
        context.draw(image, in: bounds)
        guard let flat = context.makeImage() else { throw Failure() }
        CGImageDestinationAddImage(output, flat, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        guard CGImageDestinationFinalize(output) else { throw Failure() }
    }
}

/// The menu on a shelf file.
enum FileMenu {
    /// The panel stays open while the pointer is over the menu.
    private(set) static var open = false

    static func show(for item: Shelf.Item) {
        let menu = NSMenu()
        for action in FileAction.available(for: item.url) {
            menu.addItem(self.item(action.title) { Shelf.shared.perform(action, on: item) })
        }
        menu.addItem(.separator())
        menu.addItem(self.item("AirDrop") { AirDrop.send([item.url]) })
        open = true
        menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
        open = false
        Main.delegate.controllers.forEach { $0.track(NSEvent.mouseLocation) }
    }

    /// Runs a menu item's action; the item retains it as its represented object.
    private final class Handler: NSObject {
        let action: () -> Void
        init(_ action: @escaping () -> Void) { self.action = action }
        @objc func run() { action() }
    }
    private static func item(_ title: String, _ action: @escaping () -> Void) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: #selector(Handler.run), keyEquivalent: ""), handler = Handler(action)
        item.target = handler
        item.representedObject = handler
        return item
    }
}
