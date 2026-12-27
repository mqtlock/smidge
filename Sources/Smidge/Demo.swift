#if DEBUG
import AppKit
import QuartzCore
import SwiftUI

/// Fixtures for checking the design: SMIDGE_DEMO="files,long" ./build/Smidge.app/Contents/MacOS/Smidge
/// Debug builds only. Reads no real data and never touches the real clipboard.
enum Demo {
    static let flags = Set((ProcessInfo.processInfo.environment["SMIDGE_DEMO"] ?? "").split(separator: ",").map(String.init))
    static let active = !flags.isEmpty

    static func start(_ controllers: [NotchController]) {
        let player = Player.shared, calendar = CalendarStore.shared, clipboard = Clipboard.shared
        let denied = flags.contains("denied"), unknown = flags.contains("unknown"), empty = flags.contains("empty"), long = flags.contains("long")

        if flags.contains("settings") { Main.delegate.showSettings() }
        if flags.contains("screenshots") { Screenshots.shared.start() }
        if flags.contains("light") { Appearance.light.apply() }
        if flags.contains("dark") { Appearance.dark.apply() }
        if flags.contains("music") { player.app = .appleMusic }
        player.running = flags.contains("closed") ? [] : [player.app]
        player.permissions = [player.app: denied ? .denied : unknown ? .unknown : .granted]
        if !player.running.isEmpty, !flags.contains("stopped") {
            player.playing = !flags.contains("paused")
            player.track = .init(id: "1", title: long ? "The Rise and Fall of a Very Long Song Title That Never Seems to End (Remastered 2026)" : Tour.songs[0].title,
                                  artist: long ? "An Orchestra With a Remarkably Long Name, Featuring Several Guests" : Tour.songs[0].artist, duration: 485)
            player.setPosition(131)
            player.artwork = Tour.cover(false)
        }

        clipboard.access = denied ? .blocked : unknown ? .off : .on
        if !empty {
            for i in 1...(flags.contains("few") ? 2 : 10) { clipboard.insert("\(i). " + String(repeating: "A long copied paragraph that runs well past the edge\nof the row and has line breaks. ", count: 40)) }
            if flags.contains("tour") { clipboard.items = [] ; clipboard.insert("Gate B22, boarding 18:40") }
            clipboard.insert("https://developer.apple.com/documentation/appkit/nspanel")
            clipboard.insert("hello@example.com")
        }

        Camera.shared.access = denied ? .denied : unknown ? .notDetermined : .authorized
        calendar.access = denied ? .denied : unknown ? .unknown : .granted
        if !empty {
            func event(_ day: Int, _ hour: Double, _ length: Double, _ title: String, _ color: Color, allDay: Bool = false) -> CalendarStore.Event {
                let start = Calendar.current.date(byAdding: .day, value: day, to: calendar.today)! + hour * 3600
                return .init(id: "\(day)\(title)", title: title, start: start, end: start + length * 3600, allDay: allDay, color: color)
            }
            calendar.events = [event(0, 0, 24, "Holiday", .green, allDay: true), event(0, 9, 1, "Breakfast", .orange), event(0, 23, 0.9, long ? "A quarterly planning conversation with everyone" : "Call home", .blue),
                               event(0, 13, 1.5, "Lunch with Sam", .orange), event(0, 16, 1, "Gym", .purple), event(0, 18, 1, "Dentist", .red)].sorted { ($0.allDay ? 0 : 1, $0.start) < ($1.allDay ? 0 : 1, $1.start) }
        }

        if flags.contains("shelf") {
            Shelf.shared.add(["/System/Library/CoreServices/DefaultDesktop.heic", "/System/Applications/Calendar.app", "/etc/hosts", "/System/Library/CoreServices/SystemVersion.plist", "/usr/share/dict/README", "/Library"].map { URL(filePath: $0) })
        }
        if flags.contains("kept"), let first = Shelf.shared.items.first { Shelf.shared.toggleKept(first) }
        if flags.contains("awake") { KeepAwake.shared.toggle() }
        if flags.contains("peek") { Peek.shared.show(.song(title: player.track?.title ?? "", artist: player.track?.artist ?? ""), for: 60) }
        if flags.contains("done") { Agent.show("Claude", "smidge-website") }
        if flags.contains("snip"), let image = Tour.cover(false).cgImage(forProposedRect: nil, context: nil, hints: nil) { Snip.choose(from: [(NSScreen.screens[0], image)]) }
        if flags.contains("live") { // real lookups: one song with timed lyrics, one without
            player.track = flags.contains("untimed") ? .init(id: "2", title: "Oud For Greatness", artist: "9090gate", duration: 138.5) : .init(id: "3", title: "Never Gonna Give You Up", artist: "Rick Astley", duration: 213)
            Task { try? await Task.sleep(for: .seconds(2)); print("LYRICS", Lyrics.shared.lines.count, Lyrics.shared.note); fflush(stdout) }
        }
        if flags.contains("lyrics") {
            Lyrics.shared.lines = ["Paper boats along the pier", "Every window holds a light", long ? "This is a long made-up line that needs more room than one or even two rows" : "Now the tide is coming in", "", "Leave the engine running low",
                                   "We can drift until it’s day", "Count the harbour lights with me"].enumerated().map { .init(time: 125.5 + Double($0) * 3, text: $1) }
        }
        if flags.contains("waiting") { Agent.show("Claude", "smidge-website", waiting: true) }
        if flags.contains("lock") { LockPlayer.shared.show() }
        if flags.contains("listen") { Agent.listen() }
        if flags.contains("color") { Peek.shared.show(.color(hex: "#FF9F0A", .orange), for: 60) }
        if flags.contains("typing") { Countdown.shared.beginTyping(); "3745".forEach(Countdown.shared.type) }
        if flags.contains("running") { Countdown.shared.start() }
        if flags.contains("finished") { Countdown.shared.start(now: .now - 86400) }
        for controller in controllers {
            if flags.contains("airdrop") { controller.state.dropZone = .airDrop }
            for (name, section) in [("home", Section.home), ("files", .files), ("clipboard", .clipboard), ("calendar", .calendar), ("timer", .timer), ("camera", .camera)] where flags.contains(name) {
                controller.state.section = section
                controller.state.expanded = true
            }
            if flags.contains("picker") { AirDrop.send([URL(filePath: "/etc/hosts")]) }
            if flags.contains("selftest") { Task { await selfTest(controller) } }
            if flags.contains("hovertest") { Task { await hoverTest(controller) } }
            if let tour = flags.first(where: { $0.hasSuffix("tour") && $0 != "tour" }) { Task { await Tour.run(String(tour.dropLast(4)), controller) } }
            if flags.contains("frames") { Task { await measureFrames(controller.state) } }
            if flags.contains("interrupt") {
                Task {
                    for open in [true, false, true, false, true, false] {
                        try? await Task.sleep(for: .milliseconds(open ? 600 : 160))
                        controller.state.expanded = open
                    }
                }
            }
        }
    }

    /// Clicks through the panel's own event path and prints what changed.
    private static func selfTest(_ controller: NotchController) async {
        guard let window = NSApp.windows.first(where: { $0 is NotchPanel }) else { return }
        func event(_ type: NSEvent.EventType, _ x: CGFloat, _ y: CGFloat) {
            window.sendEvent(NSEvent.mouseEvent(with: type, location: CGPoint(x: x, y: window.frame.height - y), modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!)
        }
        func click(_ x: CGFloat, _ y: CGFloat) async {
            controller.state.expanded = true
            event(.leftMouseDown, x, y)
            try? await Task.sleep(for: .milliseconds(60))
            event(.leftMouseUp, x, y)
            try? await Task.sleep(for: .milliseconds(350))
        }
        func check(_ name: String, _ ok: Bool) { print(ok ? "PASS" : "FAIL", name) }
        let state = controller.state, player = Player.shared, clipboard = Clipboard.shared
        state.expanded = true
        try? await Task.sleep(for: .milliseconds(700))
        await click(243, 119); check("play/pause", !player.playing)
        event(.leftMouseDown, 180, 98)
        for x in stride(from: 180.0, through: 236, by: 20) { event(.leftMouseDragged, x, 98); try? await Task.sleep(for: .milliseconds(30)) }
        event(.leftMouseDragged, 240, 98); event(.leftMouseUp, 240, 98)
        try? await Task.sleep(for: .milliseconds(200))
        let at = player.position(at: .now); check("scrub to the middle, got \(Int(at)) of 485", abs(at - 242) < 12)
        await click(486, 16); check("keep awake on", KeepAwake.shared.on)
        await click(486, 16); check("keep awake off", !KeepAwake.shared.on)
        await click(80, 16); check("files tab", state.section == .files)
        await click(106, 16); check("clipboard tab", state.section == .clipboard)
        await click(478, 16); check("clear", clipboard.items.isEmpty)
        await click(132, 16); check("calendar tab", state.section == .calendar)
        await click(158, 16); check("timer tab", state.section == .timer)
        await click(456, 74); check("start timer", Countdown.shared.left(at: .now) < Double(Countdown.shared.length))
        await click(456, 74); if case .paused = Countdown.shared.phase { check("pause timer", true) } else { check("pause timer", false) }
        await click(372, 74); check("cancel timer", !Countdown.shared.active)
        controller.state.expanded = true; await click(150, 74); 
        let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        check("typing takes the keyboard", window.isKeyWindow)
        check("the app in use stays in front", front != Bundle.main.bundleIdentifier)
        for (text, code) in [("9", 25), ("5", 23), ("0", 29)] as [(String, UInt16)] {
            window.sendEvent(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil,
                                              characters: text, charactersIgnoringModifiers: text, isARepeat: false, keyCode: code)!)
        }
        window.sendEvent(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil,
                                          characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36)!)
        check("typed 9:50 and return starts it", Countdown.shared.length == 590 && Countdown.shared.active)
        Countdown.shared.reset()
        try? await Task.sleep(for: .milliseconds(300))
        check("keyboard handed back", !window.isKeyWindow && !NSApp.isActive && NSWorkspace.shared.frontmostApplication?.bundleIdentifier == front)
        await click(30 + (NotchState.panelWidth + state.notch.width) / 2 + 17, 16); check("camera tab", state.section == .camera)
        await click(54, 16); check("home tab", state.section == .home)
        LockPlayer.shared.show()
        try? await Task.sleep(for: .milliseconds(300))
        if let lock = NSApp.windows.first(where: { $0 is NotchPanel && $0.isVisible && $0.frame.size == LockPlayer.frame(in: .zero).size }) {
            let was = player.playing
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                lock.sendEvent(NSEvent.mouseEvent(with: type, location: CGPoint(x: 310, y: 28), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                  windowNumber: lock.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!)
                try? await Task.sleep(for: .milliseconds(80))
            }
            check("lock screen play/pause", player.playing != was)
        } else { check("lock screen player opens", false) }
        await snipTest(check)
        check("panel never key, app never active", !window.isKeyWindow && !NSApp.isActive)
        exit(0)
    }

    /// Drags an area out of a sample picture. Covers the screen for a second.
    private static func snipTest(_ check: (String, Bool) -> Void) async {
        func wait(_ ms: Int) async { try? await Task.sleep(for: .milliseconds(ms)) }
        let screen = NSScreen.screens[0], front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        guard let image = Tour.cover(false).cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
        Snip.choose(from: [(screen, image)])
        guard let panel = NSApp.windows.first(where: { $0.level == .screenSaver && $0.isVisible }) else { return check("overlay opens", false) }
        func send(_ type: NSEvent.EventType, _ x: Double, _ y: Double) async {
            panel.sendEvent(NSEvent.mouseEvent(with: type, location: CGPoint(x: x * screen.frame.width, y: y * screen.frame.height), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                               windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!)
            await wait(40)
        }
        await send(.leftMouseDown, 0.25, 0.25); await send(.leftMouseUp, 0.25, 0.25)
        check("a click alone takes nothing", panel.isVisible)
        await send(.leftMouseDown, 0.25, 0.25); await send(.leftMouseDragged, 0.75, 0.75)
        print("SNIPWINDOW", panel.windowNumber); fflush(stdout); await wait(700)
        await send(.leftMouseUp, 0.75, 0.75)
        check("dragging takes the area", !panel.isVisible && Peek.shared.content == .note(icon: "camera.viewfinder", title: "Screenshot copied", detail: "\(image.width / 2) × \(image.height / 2)"))
        await wait(200)
        check("the app in use stays in front", NSWorkspace.shared.frontmostApplication?.bundleIdentifier == front && !NSApp.isActive)
    }

    /// Prints the gaps between drawn frames for opening, switching section and closing.
    private static func measureFrames(_ state: NotchState) async {
        func run(_ name: String, _ change: () -> Void) async {
            try? await Task.sleep(for: .milliseconds(900))
            FrameLog.samples.withLock { $0 = [] }
            let start = CACurrentMediaTime()
            change()
            try? await Task.sleep(for: .milliseconds(900))
            var frames: [(time: Double, height: Double)] = []
            for s in FrameLog.samples.withLock({ $0 }) where frames.last?.height != s.height { frames.append(s) }
            guard frames.count > 2 else { return print(name, "no frames") }
            let gaps = zip(frames.dropFirst(), frames).map { ($0.time - $1.time) * 1000 }
            let moving = gaps.prefix { $0 < 100 }.sorted()
            print(name, "first \(Int((frames[0].time - start) * 1000))ms  frames \(frames.count)  median \(String(format: "%.1f", moving[moving.count / 2]))ms  worst \(String(format: "%.1f", moving.last!))ms  over 12ms: \(moving.filter { $0 > 12 }.count)  peak height \(Int(frames.map(\.height).max()!))")
        }
        for _ in 0..<3 {
            state.section = .home
            state.mounted = true // as the hover delay does
            await run("open    ") { state.expanded = true }
            await run("calendar") { state.section = .calendar }
            await run("home    ") { state.section = .home }
            await run("close   ") { state.expanded = false }
        }
        exit(0)
    }

    /// Feeds the hover logic a quick pass and then a real dwell. Keep the pointer away from the notch.
    private static func hoverTest(_ controller: NotchController) async {
        let state = controller.state, frame = NSScreen.screens[0].frame
        let notch = CGPoint(x: frame.midX, y: frame.maxY - 5), away = CGPoint(x: frame.midX, y: frame.midY)
        func wait(_ ms: Int) async { try? await Task.sleep(for: .milliseconds(ms)) }
        func check(_ name: String, _ ok: Bool) { print(ok ? "PASS" : "FAIL", name) }
        await wait(500)
        controller.track(notch); await wait(60)
        check("content ready before opening", state.mounted && !state.expanded)
        controller.track(away); await wait(300)
        check("quick pass does not open", !state.expanded)
        await wait(600); check("content dropped after a quick pass", !state.mounted)
        controller.track(notch); await wait(200)
        check("dwell opens home", state.expanded && state.section == .home)
        controller.track(away); await wait(300)
        check("leaving closes", !state.expanded)
        await wait(700); check("content dropped after closing", !state.mounted)
        exit(0)
    }
}
#endif
