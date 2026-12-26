#if DEBUG
import AppKit

/// Scripted walks through the real panel with sample data, filmed by scripts/record-tour.swift.
/// Prints where the pointer should be, because the real one stays with the user.
enum Tour {
    static let songs: [Player.Track] = [.init(id: "1", title: "Low Tide", artist: "Harbour Lights", duration: 214),
                                        .init(id: "2", title: "Night Ferry", artist: "Harbour Lights", duration: 247)]

    /// A small landscape, so no real album cover is needed.
    static func cover(_ night: Bool) -> NSImage {
        NSImage(size: .init(width: 300, height: 300), flipped: false) { r in
            func c(_ hex: Int) -> NSColor { .init(srgbRed: CGFloat(hex >> 16) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1) }
            NSGradient(colors: night ? [c(0x3A2E6E), c(0x141B3D)] : [c(0xFFC078), c(0xF0647A)])!.draw(in: r, angle: 90)
            c(night ? 0xF4EFD9 : 0xFFF1D0).setFill()
            NSBezierPath(ovalIn: night ? .init(x: 180, y: 180, width: 62, height: 62) : .init(x: 95, y: 95, width: 110, height: 110)).fill()
            for (n, hex) in (night ? [0x2B3A78, 0x1D2A5C, 0x101939] : [0xB5476F, 0x7A3468, 0x43245A]).enumerated() {
                let wave = NSBezierPath(), base = 125 - CGFloat(n) * 40
                wave.move(to: .zero)
                for x in stride(from: 0.0, through: 300, by: 4) { wave.line(to: .init(x: x, y: base + 14 * sin(x / 42 + Double(n) * 1.9))) }
                wave.line(to: .init(x: 300, y: 0)); wave.close()
                c(hex).setFill(); wave.fill()
            }
            return true
        }
    }

    static func files() -> [URL] {
        let folder = FileManager.default.temporaryDirectory.appending(path: "Smidge Tour")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return [("Night.png", true), ("Sunset.png", false)].map { name, night in
            let url = folder.appending(path: name)
            try? NSBitmapImageRep(data: cover(night).tiffRepresentation!)!.representation(using: .png, properties: [:])!.write(to: url)
            return url
        }
    }

    static func play(_ song: Int) {
        let player = Player.shared
        player.track = songs[song]
        player.artwork = cover(song == 1)
        player.setPosition(song == 1 ? 0 : 71)
    }

    static func run(_ name: String, _ controller: NotchController) async {
        guard let window = NSApp.windows.first(where: { $0 is NotchPanel }) else { return }
        let state = controller.state, countdown = Countdown.shared
        setlinebuf(stdout)
        func log(_ line: String) { print("TOUR", CACurrentMediaTime(), line) }
        func wait(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }
        func move(_ x: Double, _ y: Double, _ seconds: Double = 0.55) async { log("move \(seconds) \(x) \(y)"); await wait(seconds + 0.05) }
        func click(_ x: Double, _ y: Double, _ seconds: Double = 0.45, then: () -> Void = {}) async {
            await move(x, y, seconds)
            log("click")
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                window.sendEvent(NSEvent.mouseEvent(with: type, location: CGPoint(x: x, y: window.frame.height - y), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                    windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!)
                await wait(0.06)
            }
            then()
        }
        func open(_ section: Section) { state.section = section; state.expanded = true }

        Player.shared.playing = true
        play(0)
        countdown.length = name == "timer" ? 300 : 1500
        CalendarStore.shared.events.removeAll { ["Dentist", "Call home"].contains($0.title) }
        await wait(1.5)
        log("start")
        switch name {
        case "hero":
            await wait(0.7)
            await move(300, 22); await wait(0.1); open(.home); await wait(0.8); log("poster"); await wait(0.5)
            await click(291, 119) { play(1) }; await wait(1.4)
            await click(106, 16); await wait(1)
            await click(150, 80, 0.35); await wait(1.1)
            await click(132, 16); await wait(1.5)
            await click(158, 16); await wait(0.7)
            await click(456, 74); await wait(0.9)
            await move(400, 225); controller.collapse(); await wait(2)
        case "files":
            await wait(0.4)
            log("grab \(files()[1].path)"); await move(330, 75, 0.9)
            open(.files); state.dropZone = .shelf; await move(230, 95, 0.6); await wait(0.3)
            log("drop"); state.dropZone = nil; Shelf.shared.add([files()[1]]); await wait(0.6); log("poster"); await wait(1.3)
            await move(420, 225, 0.6); controller.collapse(); await wait(1)
        case "glance":
            await wait(0.8)
            play(1); Peek.shared.show(.song(title: songs[1].title, artist: songs[1].artist), for: 2); await wait(0.7); log("poster"); await wait(2.2)
            Peek.shared.show(.color(hex: "#F0647A", .init(red: 0.94, green: 0.39, blue: 0.48)), for: 1.8); await wait(2.7)
            countdown.start(); await wait(1.2)
            KeepAwake.shared.toggle(); await wait(1.8)
        case "look":
            open(.home)
            await wait(0.8); log("poster"); await wait(1.2)
            Appearance.light.apply(); await wait(1.9)
            open(.calendar); await wait(1.5)
            Appearance.dark.apply(); await wait(1.5)
        default: // timer
            open(.timer)
            await wait(0.8); log("poster"); await wait(0.4)
            await click(150, 74); await wait(0.3)
            for digit in "2500" { countdown.type(digit); await wait(0.22) }
            await wait(0.4)
            await click(456, 74); await wait(1)
            await move(400, 225); controller.collapse(); await wait(1.8)
        }
        log("end")
        await wait(0.3)
        exit(0)
    }
}
#endif
