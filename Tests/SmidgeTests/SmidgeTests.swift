import AppKit
import Testing
@testable import Smidge

// Serialized: the shelf tests share one temporary folder.
@Suite(.serialized) struct SmidgeTests {

@Test func clipboardKeepsTenNewestWithoutDuplicates() {
    let c = Clipboard(pasteboard: .withUniqueName())
    for i in 1...10 { c.insert("\(i)") }
    #expect(c.items.count == 10)
    c.insert("3")
    #expect(c.items.count == 10 && c.items.first == "3")
    c.insert("11")
    #expect(c.items.count == 10 && c.items.first == "11" && !c.items.contains("1") && c.items.contains("2"))
    c.insert("  \n")
    #expect(c.items.first == "11")
}

@Test func clipboardSkipsConcealedAndTransient() {
    let pb = NSPasteboard.withUniqueName(), c = Clipboard(pasteboard: pb)
    func copy(_ text: String, marker: String? = nil) {
        pb.clearContents()
        pb.setString(text, forType: .string)
        if let marker { pb.setString("", forType: .init(marker)) }
        c.check()
    }
    copy("plain")
    copy("secret", marker: "org.nspasteboard.ConcealedType")
    copy("temporary", marker: "org.nspasteboard.TransientType")
    #expect(c.items == ["plain"])

    copy("second")
    c.copy("plain") // clicking an older entry: back on the clipboard, moved to the top, not doubled
    c.check()
    #expect(pb.string(forType: .string) == "plain" && c.items == ["plain", "second"])
}

@Test func shelfExpiresAfterFiveMinutesAndKeepsOriginals() throws {
    let original = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try Data("x".utf8).write(to: original)
    defer { try? FileManager.default.removeItem(at: original) }
    let shelf = Shelf(), copy = try Shelf.makeTemporaryFolder().appending(path: "Image.png")
    try Data("x".utf8).write(to: copy)
    let now = Date.now
    shelf.add([original, copy, original], now: now)
    #expect(shelf.items.count == 2)
    shelf.removeExpired(now: now + 299)
    #expect(shelf.items.count == 2)
    shelf.removeExpired(now: now + 300)
    #expect(shelf.items.isEmpty)
    #expect(FileManager.default.fileExists(atPath: original.path))
    #expect(!FileManager.default.fileExists(atPath: copy.path))
}

@Test func dropReadsFilesAndImageData() async {
    let pb = NSPasteboard.withUniqueName()
    pb.clearContents()
    pb.writeObjects([URL(filePath: "/etc/hosts") as NSURL, URL(filePath: "/etc/shells") as NSURL])
    var files: [URL] = []
    #expect(DropView.receive(pb) { files = $0 })
    #expect(files.map(\.lastPathComponent) == ["hosts", "shells"])

    pb.clearContents()
    pb.setData(NSImage(systemSymbolName: "star", accessibilityDescription: nil)!.tiffRepresentation!, forType: .tiff)
    let image = await withCheckedContinuation { c in _ = DropView.receive(pb) { c.resume(returning: $0) } }
    #expect(image.first?.pathExtension == "png" && NSImage(contentsOf: image[0]) != nil)

    pb.clearContents()
    pb.setString("just text", forType: .string)
    #expect(!DropView.receive(pb) { _ in })
}

@Test func multiDayEventsShowOnEachDayOnly() {
    let day = Calendar.current.dateInterval(of: .day, for: .now)!
    func event(_ a: TimeInterval, _ b: TimeInterval) -> CalendarStore.Event {
        .init(id: "", title: "", start: day.start + a, end: day.start + b, allDay: false, color: .red)
    }
    #expect(event(-3600, 3600).overlaps(day))
    #expect(!event(-3600, 0).overlaps(day)) // ends at midnight: yesterday's
    #expect(event(0, 0).overlaps(day)) // zero length
    #expect(!event(86400 * 2, 86400 * 2 + 1).overlaps(day))
}

@Test func keptFilesDoNotExpire() {
    let shelf = Shelf(), now = Date.now
    shelf.add([URL(filePath: "/etc/hosts"), URL(filePath: "/etc/shells")], now: now)
    shelf.toggleKept(shelf.items[0], now: now)
    shelf.removeExpired(now: now + 9999)
    #expect(shelf.items.map(\.name) == ["hosts"])
    shelf.add([URL(filePath: "/etc/hosts")], now: now) // dropped again: still kept
    #expect(shelf.items.count == 1 && shelf.items[0].expires == nil)
    shelf.toggleKept(shelf.items[0], now: now)
    #expect(shelf.items[0].expires == now + 300)
}

@Test func countdownPausesResumesAndFinishes() async {
    let timer = Countdown(), now = Date.now
    let total = timer.left(at: now)
    timer.start(now: now)
    #expect(abs(timer.left(at: now + 20) - (total - 20)) < 0.01)
    timer.pause(now: now + 20)
    #expect(abs(timer.left(at: now + 500) - (total - 20)) < 0.01)
    timer.start(now: now + 500)
    #expect(abs(timer.left(at: now + 510) - (total - 30)) < 0.01)
    timer.reset()
    #expect(!timer.active)
    timer.start(now: now - total) // already over
    try? await Task.sleep(for: .milliseconds(100))
    #expect(timer.phase == .finished)
    timer.reset()
}

@Test func typedTimesFillFromTheRight() {
    #expect(Countdown.seconds("130") == 90)
    #expect(Countdown.seconds("5") == 5)
    #expect(Countdown.seconds("90") == 90)
    let timer = Countdown(), old = timer.length
    defer { UserDefaults.standard.set(old, forKey: "timerSeconds") }
    func type(_ s: String) { timer.beginTyping(); s.forEach(timer.type); timer.endTyping() }
    type("0247")
    #expect(timer.length == 167)
    type("")
    #expect(timer.length == 167) // nothing typed keeps the old time
    timer.adjust(up: true)
    #expect(timer.length == 180)
    timer.adjust(up: false)
    #expect(timer.length == 120)
    type("99999")
    #expect(timer.length == Countdown.longest)
}

@Test func fileActionsMakeNewFilesAndLeaveTheSourceAlone() throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    // 3000 x 1000, left half transparent, right half noise so that it compresses badly
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 3000, pixelsHigh: 1000, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                               isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 12000, bitsPerPixel: 32)!
    memset(rep.bitmapData!, 0, 12_000_000)
    for y in 0..<1000 { for x in 1500..<3000 { let p = rep.bitmapData! + y * 12000 + x * 4; (p[0], p[1], p[2], p[3]) = (.random(in: 0...255), 90, 200, 255) } }
    let source = folder.appending(path: "a b.png"), before = rep.representation(using: .png, properties: [:])!
    try before.write(to: source)

    #expect(FileAction.available(for: source) == [.zip, .jpeg, .shrink])
    #expect(FileAction.available(for: URL(filePath: "/x.jpg")) == [.zip, .shrink])
    #expect(FileAction.available(for: URL(filePath: "/x.pdf")) == [.zip])

    let jpeg = try FileAction.jpeg.run(source, in: folder), image = NSBitmapImageRep(data: try Data(contentsOf: jpeg))!
    #expect(jpeg.lastPathComponent == "a b.jpg" && image.pixelsWide == 3000 && image.pixelsHigh == 1000)
    #expect(image.colorAt(x: 100, y: 500)!.brightnessComponent > 0.97) // transparent became white

    let small = try FileAction.shrink.run(source, in: folder), smallData = try Data(contentsOf: small)
    #expect(NSBitmapImageRep(data: smallData)!.pixelsWide == 2048 && smallData.count < before.count)

    let zip = try FileAction.zip.run(source, in: folder)
    #expect(try Data(contentsOf: zip).prefix(2) == Data("PK".utf8))
    #expect(try Data(contentsOf: source) == before)
    #expect(throws: (any Error).self) { try FileAction.shrink.run(folder.appending(path: "missing.png"), in: folder) }
}

@Test func colorsBecomeHex() {
    #expect(ColorPicker.hex(NSColor(srgbRed: 1, green: 0.624, blue: 0.039, alpha: 1)) == "#FF9F0A")
    #expect(ColorPicker.hex(NSColor(white: 0, alpha: 1)) == "#000000")
}

@Test func shelfHoldsThreeScreenshots() {
    let shelf = Shelf()
    func shot(_ n: Int) { shelf.add([URL(filePath: "/x/\(n).png")], screenshots: true) }
    shelf.add([URL(filePath: "/etc/hosts")])
    (1...3).forEach(shot)
    #expect(shelf.items.count == 4)
    shot(4)
    #expect(shelf.items.map(\.name) == ["hosts", "2.png", "3.png", "4.png"])
    shelf.toggleKept(shelf.items[1]) // keep 2.png: it no longer counts
    shot(5); shot(6)
    #expect(shelf.items.map(\.name) == ["hosts", "2.png", "4.png", "5.png", "6.png"])
}

@Test func followsTheAppThatIsPlaying() {
    func snapshot(_ playing: Bool) -> PlayerScript.Snapshot { .init(playing: playing, position: 0, track: .init(), artworkURL: "") }
    #expect(Player.choose(current: .spotify, from: [.spotify: snapshot(false), .appleMusic: snapshot(true)]) == .appleMusic)
    #expect(Player.choose(current: .appleMusic, from: [.spotify: snapshot(false), .appleMusic: snapshot(false)]) == .appleMusic)
    #expect(Player.choose(current: .spotify, from: [.appleMusic: snapshot(false)]) == .appleMusic)
    #expect(Player.choose(current: .spotify, from: [:]) == nil)
}

@Test func readsBothPlaybackNotifications() {
    let spotify = Player.track(from: ["Track ID": "spotify:track:1", "Name": "A", "Artist": "B", "Duration": 200_000], .spotify)
    #expect(spotify == .init(id: "spotify:track:1", title: "A", artist: "B", duration: 200))
    // Music sends its ID as a signed number, but AppleScript gives the same one as hex.
    let music = Player.track(from: ["PersistentID": Int64(-2), "Name": "A", "Artist": "B", "Total Time": 185_500], .appleMusic)
    #expect(music == .init(id: "FFFFFFFFFFFFFFFE", title: "A", artist: "B", duration: 185.5))
}
}

@Test func claudeHookIsAddedAndRemovedWithoutTouchingTheRest() throws {
    let mine = #"{"model":"opus","hooks":{"Stop":[{"hooks":[{"type":"command","command":"say hi"}]}],"PreToolUse":[]}}"#
    let app = "/Applications/Smidge.app/Contents/MacOS/Smidge"
    let on = try Agent.edit(Data(mine.utf8), app: app), twice = try Agent.edit(on, app: app)
    #expect(String(decoding: on, as: UTF8.self).contains("waiting Claude --hook"))
    #expect(Agent.isConnected(on) && on == twice && !Agent.isConnected(Data(mine.utf8)))
    // An entry from another place, or from before the rename, is replaced and not doubled.
    let old = Data(#"{"model":"opus","hooks":{"Stop":[{"hooks":[{"type":"command","command":"say hi"}]},{"hooks":[{"type":"command","command":"\"/Applications/Isle.app/Contents/MacOS/Isle\" done Claude --hook"}]}],"PreToolUse":[]}}"#.utf8)
    #expect(Agent.isConnected(old) && !Agent.sameCommands(old, on))
    #expect(try Agent.sameCommands(Agent.edit(old, app: app), on))
    let off = try Agent.edit(on, app: nil)
    #expect(try JSONSerialization.jsonObject(with: off) as? NSDictionary == JSONSerialization.jsonObject(with: Data(mine.utf8)) as? NSDictionary)
    #expect(try Agent.edit(Agent.edit(Data("{}".utf8), app: app), app: nil) == Agent.edit(Data("{}".utf8), app: nil))
    for bad in ["", "[]", "{ // comment\n}", #"{"hooks":[]}"#, #"{"hooks":{"Stop":"x"}}"#, #"{"hooks":{"Notification":"x"}}"#] {
        #expect(throws: (any Error).self) { try Agent.edit(Data(bad.utf8), app: app) }
    }
    #expect(Agent.project(from: Data(#"{"cwd":"/a/my app"}"#.utf8)) == "my app" && Agent.project(from: Data("x".utf8)) == "")
}

@Test func screenshotAreaBecomesPixels() {
    let view = CGSize(width: 100, height: 50), image = CGSize(width: 200, height: 100)
    #expect(Snip.pixels(CGRect(x: 0, y: 40, width: 20, height: 10), in: view, image: image) == CGRect(x: 0, y: 0, width: 40, height: 20))
    #expect(Snip.pixels(CGRect(x: 90, y: 0, width: 30, height: 10), in: view, image: image) == CGRect(x: 180, y: 80, width: 20, height: 20))
}

@Test func statsAreInRange() throws {
    #expect(Stats.load(.init(busy: 10, total: 100), .init(busy: 35, total: 200)) == 0.25)
    #expect(Stats.load(.init(busy: 10, total: 100), .init(busy: 10, total: 100)) == nil)
    #expect((0.05...1).contains(Stats.memoryInUse()))
    #expect(Stats.disk().free > 0 && (0...1).contains(Stats.disk().used))
    #expect(try #require(Stats.ticks()).total > 0)
}

@Test func screenshotIsCopiedAsAPicture() throws {
    let board = NSPasteboard.withUniqueName(), rep = NSBitmapImageRep(cgImage: Tour.cover(false).cgImage(forProposedRect: nil, context: nil, hints: nil)!)
    defer { board.releaseGlobally() }
    #expect(Snip.copy(try #require(rep.representation(using: .png, properties: [:])), to: board))
    let pasted = try #require(board.readObjects(forClasses: [NSImage.self])?.first as? NSImage)
    #expect(pasted.representations.first?.pixelsWide == rep.pixelsWide)
}

@Test func lockPlayerSitsCenteredAboveThePassword() {
    let frame = LockPlayer.frame(in: CGRect(x: 100, y: -50, width: 1512, height: 982))
    #expect(frame.midX == 856 && frame.minY == 200)
}

@Test func lyricsFollowTheSong() throws {
    let lines = Lyrics.parse("[ar:Someone]\n[00:10.50] second\n[00:01.00][01:02.25] first\n[00:20.00]\nno time")
    #expect(lines == [.init(time: 1, text: "first"), .init(time: 10.5, text: "second"), .init(time: 20, text: ""), .init(time: 62.25, text: "first")])
    #expect([0, 5, 10.5, 30, 70].map { Lyrics.index(lines, at: $0) } == [nil, 0, 1, 2, 3])
    // Another version's times would not fit, and one without times is no use.
    let songs = [Lyrics.Song(duration: 300, syncedLyrics: "[00:01] long"), .init(duration: 200, syncedLyrics: nil), .init(duration: 202, syncedLyrics: "[00:01] right")]
    #expect(Lyrics.choose(songs, duration: 200).first?.text == "right" && Lyrics.choose(songs, duration: 100).isEmpty)
    let url = try #require(Lyrics.address(.init(title: "A+B (feat. C) - Remastered 2011", artist: "D & E")))
    #expect(url.absoluteString == "https://lrclib.net/api/search?track_name=A%2BB&artist_name=D%20%26%20E")
}

@Test func swipeSkipsOncePerGesture() {
    var swipe = Swipe()
    #expect(swipe.add(x: -30, y: 2, began: true) == nil && swipe.add(x: -30, y: 2, began: false) == 1 && swipe.add(x: -90, y: 0, began: false) == nil)
    #expect(swipe.add(x: 50, y: 0, began: true) == -1)
    #expect(swipe.add(x: 50, y: 60, began: true) == nil) // mostly up or down
}

@Test func noTabHidesBehindTheNotch() {
    for width in [160.0, 185, 200, 230] {
        let end = NotchState.padding - 5 + CGFloat(NotchState.tabsLeft(ofNotch: width)) * NotchState.tabWidth
        #expect(end <= (NotchState.panelWidth - width) / 2)
    }
}
