import AppKit
import Observation

/// What is playing, in Spotify or Apple Music. Follows whichever was played last.
@Observable final class Player {
    static let shared = Player()

    nonisolated struct Track: Equatable, Sendable {
        var id = "", title = "", artist = ""
        var duration = 0.0
    }
    enum Access { case unknown, granted, denied }

    var running: Set<MusicApp> = []
    var permissions: [MusicApp: Access] = [:]
    var app = MusicApp.spotify
    var playing = false
    var track: Track?
    var artwork: NSImage?
    private var position = 0.0
    private var positionDate = Date.now
    /// Which cover `artwork` is, so it is only fetched when it changes.
    @ObservationIgnored private var artworkKey = ""
    @ObservationIgnored private var refreshing: Task<Void, Never>?
    @ObservationIgnored private let queue = DispatchQueue(label: "smidge.player", qos: .userInitiated)

    var access: Access { permissions[app] ?? .unknown }
    var showsTrack: Bool { running.contains(app) && access == .granted && track != nil }

    private init() {
        #if DEBUG
        if Demo.active { return }
        #endif
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            workspace.addObserver(self, selector: #selector(appsChanged), name: name, object: nil)
        }
        for app in MusicApp.allCases {
            DistributedNotificationCenter.default().addObserver(self, selector: #selector(playbackChanged), name: app.notification,
                                                                object: nil, suspensionBehavior: .deliverImmediately)
            if script(for: app) != nil { running.insert(app) }
        }
        if !running.contains(app), let other = running.first { app = other }
        refresh()
    }

    private func script(for app: MusicApp) -> PlayerScript? {
        #if DEBUG
        if Demo.active { return nil }
        #endif
        return NSRunningApplication.runningApplications(withBundleIdentifier: app.rawValue).first { !$0.isTerminated }
            .map { PlayerScript(app: app, pid: $0.processIdentifier) }
    }

    @objc private func appsChanged(_ note: Notification) {
        let changed = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
        guard let changed = changed?.bundleIdentifier.flatMap(MusicApp.init) else { return }
        if note.name == NSWorkspace.didLaunchApplicationNotification {
            running.insert(changed)
        } else {
            running.remove(changed)
            if changed == app { clear() }
        }
        if !running.contains(app), let other = running.first { app = other }
        refresh()
    }

    /// Works without any permission, so the collapsed state is right even before access is granted.
    @objc private func playbackChanged(_ note: Notification) {
        guard let source = MusicApp.allCases.first(where: { $0.notification == note.name }), running.contains(source),
              let info = note.userInfo, let state = info["Player State"] as? String else { return }
        // Only starting to play takes over from the other app.
        guard source == app || state == "Playing" else { return }
        guard state != "Stopped" else { clear(); return refresh() }
        let old = track
        if source != app {
            app = source
            artwork = nil
            artworkKey = ""
        }
        playing = state == "Playing"
        track = Self.track(from: info, source)
        // Music leaves the position out; the refresh below fills it in.
        if let seconds = (info["Playback Position"] as? NSNumber)?.doubleValue { setPosition(seconds) } else if !same(old, track) { setPosition(0) }
        if playing, old != nil, let track, !same(old, track), !track.title.isEmpty { Peek.shared.show(.song(title: track.title, artist: track.artist)) }
        refresh()
    }

    static func track(from info: [AnyHashable: Any], _ app: MusicApp) -> Track {
        let id = app == .spotify ? info["Track ID"] as? String : (info["PersistentID"] as? NSNumber).map { String(format: "%016llX", $0.uint64Value) }
        let milliseconds = (info[app == .spotify ? "Duration" : "Total Time"] as? NSNumber)?.doubleValue
        return Track(id: id ?? "", title: info["Name"] as? String ?? "", artist: info["Artist"] as? String ?? "", duration: (milliseconds ?? 0) / 1000)
    }
    private func same(_ a: Track?, _ b: Track?) -> Bool { a?.title == b?.title && a?.artist == b?.artist }

    private func clear() {
        refreshing?.cancel()
        (playing, track, artwork, artworkKey) = (false, nil, nil, "")
    }

    /// Reads the player. Never triggers the permission prompt; `connect` does.
    func refresh() {
        refreshing?.cancel()
        // While one app plays there is no need to ask the other.
        let order = playing ? [app] : [app] + MusicApp.allCases.filter { $0 != app }
        let scripts = order.compactMap(script)
        guard !scripts.isEmpty else { return }
        refreshing = Task {
            var found: [MusicApp: PlayerScript.Snapshot] = [:]
            for script in scripts {
                let (status, snapshot, answered) = await run { () -> (OSStatus, PlayerScript.Snapshot?, Bool) in
                    let status = script.permission(ask: false)
                    guard status == noErr else { return (status, nil, true) }
                    do { return (noErr, try script.snapshot(), true) } catch { return (noErr, nil, false) }
                }
                guard !Task.isCancelled else { return }
                apply(status: status, to: script.app)
                // No permission or no answer: keep what the notifications told us.
                if script.app == app, status != noErr || !answered, track != nil { return }
                found[script.app] = snapshot
            }
            guard let best = Self.choose(current: app, from: found), let now = found[best], let script = scripts.first(where: { $0.app == best }) else {
                return clear()
            }
            app = best
            playing = now.playing
            setPosition(now.position)
            if track != now.track { track = now.track }
            await loadArtwork(now, script)
        }
    }

    /// The app that is playing, or else the current one, or else any with a track.
    static func choose(current: MusicApp, from found: [MusicApp: PlayerScript.Snapshot]) -> MusicApp? {
        let order = [current] + MusicApp.allCases.filter { $0 != current }
        return order.first { found[$0]?.playing == true } ?? order.first { found[$0] != nil }
    }

    /// The user asked to connect: this is the one place that may show the macOS prompt.
    func connect() {
        guard let script = script(for: app) else { return }
        Task {
            apply(status: await run { script.permission(ask: true) }, to: script.app)
            refresh()
        }
    }

    private func apply(status: OSStatus, to app: MusicApp) {
        switch status {
        case noErr: permissions[app] = .granted
        case OSStatus(errAEEventNotPermitted): permissions[app] = .denied
        case -1744: permissions[app] = .unknown // errAEEventWouldRequireUserConsent
        default: break // The app was busy or quitting; keep what we knew.
        }
    }

    private func loadArtwork(_ now: PlayerScript.Snapshot, _ script: PlayerScript) async {
        let key = script.app == .spotify ? now.artworkURL : now.track.id + now.track.title
        guard key != artworkKey || artwork == nil else { return }
        artworkKey = key
        var image: NSImage?
        if script.app == .spotify {
            if let url = URL(string: now.artworkURL), url.scheme == "https", let (data, _) = try? await URLSession.shared.data(from: url) { image = NSImage(data: data) }
        } else {
            image = await run { script.artworkData() }.flatMap { NSImage(data: $0) }
            if image == nil { // Music may still be fetching the cover of a song that just started.
                try? await Task.sleep(for: .seconds(1.5))
                guard !Task.isCancelled else { return }
                image = await run { script.artworkData() }.flatMap { NSImage(data: $0) }
            }
        }
        if artworkKey == key, !Task.isCancelled { artwork = image }
    }

    // MARK: Playback

    func position(at date: Date) -> Double {
        min(max(position + (playing ? date.timeIntervalSince(positionDate) : 0), 0), track?.duration ?? 0)
    }
    func setPosition(_ seconds: Double) { (position, positionDate) = (seconds, .now) }

    func seek(to seconds: Double) {
        setPosition(seconds)
        perform { try $0.seek(to: seconds) }
    }
    func playPause() {
        setPosition(position(at: .now))
        playing.toggle()
        perform { try $0.command("PlPs") }
    }
    func next() { perform { try $0.command("Next") } }
    func previous() { perform { try $0.command($0.app == .spotify ? "Prev" : "Back") } } // both restart the song first

    private func perform(_ work: @escaping @Sendable (PlayerScript) throws -> Void) {
        guard let script = script(for: app) else { return }
        Task { if await run({ (try? work(script)) == nil }) { refresh() } }
    }

    private func run<T: Sendable>(_ work: @escaping @Sendable () -> T) async -> T {
        await withCheckedContinuation { c in queue.async { c.resume(returning: work()) } }
    }
}
