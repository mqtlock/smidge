import AppKit
import Carbon.HIToolbox
import ScreenCaptureKit

/// Option-Shift-4: the screen freezes, and the area that is dragged out is copied, saved and put on the shelf.
enum Snip {
    private static var panels: [SnipPanel] = []
    private static var starting = false
    static var folder: URL { URL.picturesDirectory.appending(path: "Screenshots", directoryHint: .isDirectory) }

    /// A Carbon hot key needs no permission, unlike watching the keyboard.
    static func registerHotKey() {
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)), key: EventHotKeyRef?
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            MainActor.assumeIsolated { Snip.begin() }
            return noErr
        }, 1, &type, nil, nil)
        let status = RegisterEventHotKey(UInt32(kVK_ANSI_4), UInt32(optionKey | shiftKey), EventHotKeyID(signature: 0x534D4447, id: 1), GetApplicationEventTarget(), 0, &key)
        if status != noErr { NSLog("Smidge: Option-Shift-4 is taken by another app (%d)", status) }
    }

    static func begin() {
        guard panels.isEmpty, !starting else { return }
        // The first time, macOS shows its own question.
        guard CGPreflightScreenCaptureAccess() else { _ = CGRequestScreenCaptureAccess(); return }
        starting = true
        Main.delegate.controllers.forEach { $0.collapse() }
        Task {
            defer { starting = false }
            do {
                let displays = try await SCShareableContent.current.displays
                var shots: [(NSScreen, CGImage)] = []
                for screen in NSScreen.screens {
                    guard let display = displays.first(where: { $0.displayID == screen.displayID }) else { continue }
                    let config = SCStreamConfiguration()
                    config.width = Int(screen.frame.width * screen.backingScaleFactor)
                    config.height = Int(screen.frame.height * screen.backingScaleFactor)
                    config.showsCursor = false
                    shots.append((screen, try await SCScreenshotManager.captureImage(contentFilter: SCContentFilter(display: display, excludingWindows: []), configuration: config)))
                }
                choose(from: shots)
            } catch { NSSound.beep() }
        }
    }

    static func choose(from shots: [(NSScreen, CGImage)]) {
        panels = shots.map { SnipPanel(screen: $0.0, image: $0.1) }
        panels.forEach { $0.orderFrontRegardless() }
        // Only for Return and Escape. The app in use stays active.
        (panels.first { $0.frame.contains(NSEvent.mouseLocation) } ?? panels.first)?.makeKey()
    }

    static func finish(_ image: CGImage?) {
        panels.forEach { $0.orderOut(nil) }
        panels = []
        guard let image else { return }
        let rep = NSBitmapImageRep(cgImage: image)
        guard let png = rep.representation(using: .png, properties: [:]) else { return NSSound.beep() }
        #if DEBUG
        if Demo.active { print("SNIP", image.width, image.height); return Peek.shared.show(note(image)) }
        #endif
        let copied = copy(png, to: .general)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let file = folder.appending(path: "Screenshot \(Date.now.formatted(.verbatim("\(year: .defaultDigits)-\(month: .twoDigits)-\(day: .twoDigits) \(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)).\(minute: .twoDigits).\(second: .twoDigits)", timeZone: .current, calendar: .current))).png")
            try png.write(to: file, options: .withoutOverwriting)
            Shelf.shared.add([file], screenshots: true)
        } catch { NSSound.beep() }
        if copied { Peek.shared.show(note(image)) } else { NSSound.beep() }
    }

    static func copy(_ png: Data, to pasteboard: NSPasteboard) -> Bool {
        pasteboard.clearContents()
        return pasteboard.setData(png, forType: .png)
    }

    private static func note(_ image: CGImage) -> Peek.Content { .note(icon: "camera.viewfinder", title: "Screenshot copied", detail: "\(image.width) × \(image.height)") }

    /// From points counted up from the bottom to pixels counted down from the top.
    static func pixels(_ r: CGRect, in view: CGSize, image: CGSize) -> CGRect {
        let x = image.width / view.width, y = image.height / view.height
        return CGRect(x: r.minX * x, y: (view.height - r.maxY) * y, width: r.width * x, height: r.height * y).integral
            .intersection(CGRect(origin: .zero, size: image))
    }
}

extension NSScreen {
    var displayID: CGDirectDisplayID? { deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID }
}

private final class SnipPanel: NSPanel {
    init(screen: NSScreen, image: CGImage) {
        super.init(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = .screenSaver
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        hasShadow = false
        animationBehavior = .none
        contentView = SnipView(image: image, size: screen.frame.size)
        setFrame(screen.frame, display: false)
    }
    override var canBecomeKey: Bool { true }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// Built from layers, so following the pointer never redraws the picture.
private final class SnipView: NSView {
    private let image: CGImage
    private let shade = CAShapeLayer(), border = CAShapeLayer(), grid = CAShapeLayer(), cross = CAShapeLayer()
    private let label = Tag(), hint = Tag()
    private var start: CGPoint?
    private var selection = CGRect.zero

    init(image: CGImage, size: CGSize) {
        self.image = image
        super.init(frame: CGRect(origin: .zero, size: size))
        wantsLayer = true
        layer?.contents = image
        shade.fillColor = NSColor(white: 0, alpha: 0.45).cgColor
        shade.fillRule = .evenOdd
        for (line, color, width) in [(cross, NSColor(white: 1, alpha: 0.45), 1), (grid, NSColor(white: 1, alpha: 0.4), 0.5), (border, .white, 1.5)] as [(CAShapeLayer, NSColor, CGFloat)] {
            line.fillColor = nil
            line.strokeColor = color.cgColor
            line.lineWidth = width
        }
        [shade, cross, grid, border].forEach { layer?.addSublayer($0) }
        [label, hint].forEach(addSubview)
        label.isHidden = true
        hint.text = "Drag to choose an area.  Return takes the whole screen.  Esc cancels."
        hint.setFrameOrigin(CGPoint(x: (size.width - hint.frame.width) / 2, y: size.height * 0.12))
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .mouseEnteredAndExited, .cursorUpdate, .activeAlways], owner: self))
        update(nil)
    }
    required init?(coder: NSCoder) { fatalError() }

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func cursorUpdate(with event: NSEvent) { NSCursor.crosshair.set() }
    override func mouseEntered(with event: NSEvent) { window?.makeKey() }
    override func mouseExited(with event: NSEvent) { if start == nil { update(nil) } }
    override func mouseMoved(with event: NSEvent) { NSCursor.crosshair.set(); update(convert(event.locationInWindow, from: nil)) }
    override func mouseDown(with event: NSEvent) { start = convert(event.locationInWindow, from: nil); hint.isHidden = true }
    override func mouseDragged(with event: NSEvent) { update(convert(event.locationInWindow, from: nil)) }
    override func mouseUp(with event: NSEvent) {
        start = nil
        // A click, or a slip of the hand, starts over instead of taking a speck.
        guard selection.width >= 5, selection.height >= 5 else { hint.isHidden = false; selection = .zero; return update(convert(event.locationInWindow, from: nil)) }
        Snip.finish(image.cropping(to: Snip.pixels(selection, in: bounds.size, image: CGSize(width: image.width, height: image.height))))
    }
    override func rightMouseDown(with event: NSEvent) { Snip.finish(nil) }
    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 53: Snip.finish(nil)
        case 36, 76: Snip.finish(image)
        default: break
        }
    }

    private func update(_ p: CGPoint?) {
        CATransaction.begin(); CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        if let start, let p {
            let q = CGPoint(x: min(max(p.x, 0), bounds.width), y: min(max(p.y, 0), bounds.height))
            selection = CGRect(x: min(start.x, q.x), y: min(start.y, q.y), width: abs(q.x - start.x), height: abs(q.y - start.y))
        }
        let on = start != nil && !selection.isEmpty, r = selection
        let hole = CGMutablePath(); hole.addRect(bounds); if on { hole.addRect(r) }
        shade.path = hole
        border.path = on ? CGPath(rect: r, transform: nil) : nil
        let thirds = CGMutablePath(), lines = CGMutablePath()
        if on {
            for n in [1.0, 2.0] {
                thirds.addLines(between: [CGPoint(x: r.minX + r.width * n / 3, y: r.minY), CGPoint(x: r.minX + r.width * n / 3, y: r.maxY)])
                thirds.addLines(between: [CGPoint(x: r.minX, y: r.minY + r.height * n / 3), CGPoint(x: r.maxX, y: r.minY + r.height * n / 3)])
            }
        } else if let p {
            lines.addLines(between: [CGPoint(x: p.x, y: 0), CGPoint(x: p.x, y: bounds.height)])
            lines.addLines(between: [CGPoint(x: 0, y: p.y), CGPoint(x: bounds.width, y: p.y)])
        }
        grid.path = thirds; cross.path = lines
        label.isHidden = !on
        if on {
            let size = Snip.pixels(r, in: bounds.size, image: CGSize(width: image.width, height: image.height)).size
            label.text = "\(Int(size.width)) × \(Int(size.height))"
            let below = r.minY - label.frame.height - 8
            label.setFrameOrigin(CGPoint(x: min(max(r.midX - label.frame.width / 2, 8), bounds.width - label.frame.width - 8), y: below > 8 ? below : r.minY + 8))
        }
    }

    private final class Tag: NSView {
        private let field = NSTextField(labelWithString: "")
        var text = "" { didSet {
            field.stringValue = text
            field.sizeToFit()
            setFrameSize(CGSize(width: field.frame.width + 22, height: field.frame.height + 12))
            field.setFrameOrigin(CGPoint(x: 11, y: 6))
        } }
        init() {
            super.init(frame: .zero)
            wantsLayer = true
            layer?.backgroundColor = NSColor(white: 0, alpha: 0.82).cgColor
            layer?.cornerRadius = 9
            field.font = .monospacedDigitSystemFont(ofSize: 13, weight: .medium)
            field.textColor = .white
            addSubview(field)
        }
        required init?(coder: NSCoder) { fatalError() }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}
