import AppKit

@main enum Main {
    static let delegate = AppDelegate()
    static func main() {
        if Agent.send(CommandLine.arguments) { return }
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.delegate = delegate
        app.run()
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private(set) var controllers: [NotchController] = []
    private var statusItem: NSStatusItem?
    var settingsWindow: NSWindow?
    private var dragBaseline = 0
    private var fileDrag = false
    private var swipe = Swipe()
    private var trackedScreens: [String] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        Appearance.current.apply()
        rebuild()
        statusItem = makeStatusItem()
        #if DEBUG
        if Demo.active { Demo.start(controllers) } else { resumeWatching() }
        #else
        resumeWatching()
        #endif
        NotificationCenter.default.addObserver(self, selector: #selector(rebuild), name: NSApplication.didChangeScreenParametersNotification, object: nil)

        dragBaseline = NSPasteboard(name: .drag).changeCount
        let events: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDown, .leftMouseUp, .leftMouseDragged]
        // Global sees events meant for other apps, local sees our own. Neither needs a permission for the mouse.
        _ = NSEvent.addGlobalMonitorForEvents(matching: events) { [weak self] in self?.pointer($0.type) }
        _ = NSEvent.addLocalMonitorForEvents(matching: events) { [weak self] in self?.pointer($0.type); return $0 }
        _ = NSEvent.addGlobalMonitorForEvents(matching: .scrollWheel) { [weak self] in self?.scrolled($0) }
        _ = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] in self?.scrolled($0); return $0 }
    }

    private func scrolled(_ event: NSEvent) {
        if Player.shared.showsTrack, controllers.contains(where: { $0.takesSwipe(at: NSEvent.mouseLocation) }) { swipe.handle(event) }
    }

    private func resumeWatching() {
        Clipboard.shared.resume()
        Screenshots.shared.start()
        Agent.listen()
        Agent.repair()
        Snip.registerHotKey()
        LockPlayer.shared.start()
    }

    func applicationWillTerminate(_ notification: Notification) { Shelf.shared.removeTemporaryFiles() }

    /// Screens changed: one notch per screen.
    @objc private func rebuild() {
        let now = NSScreen.screens.map { "\($0.frame)\($0.safeAreaInsets.top)" }
        guard now != trackedScreens else { return }
        trackedScreens = now
        controllers.forEach { $0.close() }
        controllers = NSScreen.screens.map(NotchController.init)
    }

    private func pointer(_ type: NSEvent.EventType) {
        let p = NSEvent.mouseLocation
        switch type {
        case .leftMouseDown:
            dragBaseline = NSPasteboard(name: .drag).changeCount
            controllers.forEach { $0.pressed(at: p) }
        case .leftMouseUp:
            fileDrag = false
        case .leftMouseDragged where !fileDrag && controllers.contains { $0.isNear(p) }:
            let drag = NSPasteboard(name: .drag)
            fileDrag = drag.changeCount != dragBaseline && drag.availableType(from: DropView.types) != nil
        default: break
        }
        controllers.forEach { $0.track(p, fileDrag: fileDrag) }
    }
}
