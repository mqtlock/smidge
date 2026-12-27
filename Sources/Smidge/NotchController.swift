import AppKit
import SwiftUI

/// Never key or main, so it cannot take focus from the app in use.
final class NotchPanel: NSPanel {
    /// The exception: the user clicked the timer's digits to type a time. Their app stays active.
    private var typing = false
    override var canBecomeKey: Bool { typing }

    func setTyping(_ on: Bool) {
        guard on != typing else { return }
        typing = on
        if on {
            makeKeyAndOrderFront(nil)
        } else if isKeyWindow {
            // Leaving the screen for an instant is what hands the keyboard back.
            orderOut(nil)
            orderFrontRegardless()
        }
    }
    override func resignKey() {
        super.resignKey()
        typing = false
        Countdown.shared.endTyping()
    }
    override func sendEvent(_ event: NSEvent) {
        guard typing, event.type == .keyDown, !event.modifierFlags.contains(.command) else { return super.sendEvent(event) }
        let countdown = Countdown.shared
        switch event.keyCode {
        case 36, 76: countdown.start(); setTyping(false) // return, enter
        case 53: countdown.endTyping(keep: false); setTyping(false) // escape
        case 51: countdown.deleteDigit()
        default: if let c = event.characters?.first, ("0"..."9").contains(c) { countdown.type(c) }
        }
    }
    override var canBecomeMain: Bool { false }
    // The panel belongs above the menu bar; AppKit would push it below.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

final class NotchHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// One notch on one screen: window, hover logic and click-through.
final class NotchController {
    let state: NotchState
    private let panel: NotchPanel
    private let top: CGPoint
    private var hovering = false
    private var pressBeganInside = false
    private var pending: Task<Void, Never>?

    init(screen: NSScreen) {
        state = NotchState(screen: screen)
        let centerX = screen.auxiliaryTopLeftArea.flatMap { l in screen.auxiliaryTopRightArea.map { (l.maxX + $0.minX) / 2 } }
        top = CGPoint(x: centerX ?? screen.frame.midX, y: screen.frame.maxY - state.topInset)

        let size = CGSize(width: NotchState.panelWidth + 60, height: 370)
        panel = NotchPanel(contentRect: CGRect(x: top.x - size.width / 2, y: screen.frame.maxY - size.height, width: size.width, height: size.height),
                           styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.ignoresMouseEvents = true

        let drop = DropView(controller: self)
        let host = NotchHostingView(rootView: RootView(state: state))
        host.sizingOptions = []
        host.safeAreaRegions = []
        host.frame = drop.bounds
        host.autoresizingMask = [.width, .height]
        drop.addSubview(host)
        panel.contentView = drop
        state.setTyping = { [weak panel] in panel?.setTyping($0) }
        panel.orderFrontRegardless()
    }

    func close() {
        pending?.cancel()
        panel.orderOut(nil)
    }

    /// The visible body in screen coordinates, reaching slightly past the top edge where the pointer stops.
    private var visibleRect: CGRect {
        let s = state.bodySize
        return CGRect(x: top.x - s.width / 2, y: top.y - s.height, width: s.width, height: s.height + state.topInset + 2)
    }

    func isNear(_ p: CGPoint) -> Bool { visibleRect.insetBy(dx: -60, dy: -60).contains(p) }

    /// Closed or on Home; the other sections have nothing to do with the song.
    func takesSwipe(at p: CGPoint) -> Bool { visibleRect.contains(p) && (!state.expanded || state.section == .home) }

    func pressed(at p: CGPoint) { pressBeganInside = state.expanded && visibleRect.contains(p) }

    /// Called for every pointer event; does nothing unless the pointer crosses the edge.
    func track(_ p: CGPoint, fileDrag: Bool = false) {
        guard !FileMenu.open, !ColorPicker.active else { return }
        let inside = fileDrag ? (state.expanded ? visibleRect.insetBy(dx: -20, dy: -20).contains(p) : isNear(p)) : visibleRect.contains(p)
        let ignore = !(inside && (state.expanded || fileDrag))
        if panel.ignoresMouseEvents != ignore { panel.ignoresMouseEvents = ignore }

        // Holding the scrubber may leave the panel; wait for the release.
        let want = inside || (!fileDrag && pressBeganInside && NSEvent.pressedMouseButtons & 1 == 1)
        guard want != hovering else { return }
        hovering = want
        pending?.cancel()
        pending = nil
        // A timer that has gone off is what the user is opening the panel for.
        let section: Section = fileDrag ? .files : Countdown.shared.phase == .finished ? .timer : .home
        if want, !state.expanded { prepare(section) }
        guard want != state.expanded else { return unmountLater() }
        pending = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(want ? (fileDrag ? 40 : 130) : 200))
            guard !Task.isCancelled, let self else { return }
            if want { self.open(section) } else { self.collapse() }
        }
    }

    private func prepare(_ section: Section) {
        if section == .home { Player.shared.refresh() }
        state.section = section
        state.mounted = true
    }

    /// Drops the hidden content once it has faded, so nothing runs while collapsed.
    private func unmountLater() {
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(600))
            guard let self, !self.state.expanded, !self.hovering else { return }
            self.state.mounted = false
        }
    }

    func open(_ section: Section) {
        state.section = section
        state.expanded = true
        track(NSEvent.mouseLocation, fileDrag: section == .files)
    }

    func collapse() {
        pending?.cancel()
        hovering = false
        if state.section == .timer, Countdown.shared.phase == .finished { Countdown.shared.reset() }
        state.dropZone = nil
        Countdown.shared.endTyping()
        panel.setTyping(false)
        state.expanded = false
        panel.ignoresMouseEvents = true
        unmountLater()
    }

    func dropZone(at p: CGPoint) -> DropZone {
        p.x > visibleRect.maxX - NotchState.padding - NotchState.airDropWidth - 6 ? .airDrop : .shelf
    }
}
