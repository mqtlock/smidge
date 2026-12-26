import AppKit
import Observation

@Observable final class Spotify {
    static let shared = Spotify()
    nonisolated static let bundleID = "com.spotify.client"

    nonisolated struct Track: Equatable, Sendable {
        var id = "", title = "", artist = ""
        var duration = 0.0
    }
    enum Access { case unknown, granted, denied }

    var running = false
    var access = Access.unknown
    var playing = false
    var track: Track?
    var artwork: NSImage?
    private var position = 0.0
    private var positionDate = Date.now
    @ObservationIgnored private var artworkURL = ""
    @ObservationIgnored private var refreshing: Task<Void, Never>?
    @ObservationIgnored private let queue = DispatchQueue(label: "island.spotify", qos: .userInitiated)

    var showsTrack: Bool { running && access == .granted && track != nil }

    private init() {
        #if DEBUG
        if Demo.active { return }
        #endif
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            workspace.addObserver(self, selector: #selector(appsChanged), name: name, object: nil)
        }
        DistributedNotificationCenter.default().addObserver(self, selector: #selector(playbackChanged),
            name: .init("com.spotify.client.PlaybackStateChanged"), object: nil, suspensionBehavior: .deliverImmediately)
        running = script != nil
        refresh()
    }

    private var script: SpotifyScript? {
        #if DEBUG
        if Demo.active { return nil }
        #endif
        return NSRunningApplication.runningApplications(withBundleIdentifier: Self.bundleID).first { !$0.isTerminated }
            .map { SpotifyScript(pid: $0.processIdentifier) }
    }

    @objc private func appsChanged(_ note: Notification) {
        let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
        guard app?.bundleIdentifier == Self.bundleID else { return }
        running = note.name == NSWorkspace.didLaunchApplicationNotification
        if running { refresh() } else { clear() }
    }

    /// Works without any permission, so the collapsed state is right even before access is granted.
    @objc private func playbackChanged(_ note: Notification) {
        guard running, let info = note.userInfo, let state = info["Player State"] as? String else { return }
        guard state != "Stopped" else { return clear() }
        playing = state == "Playing"
        setPosition(info["Playback Position"] as? Double ?? 0)
        let old = track
        track = Track(id: info["Track ID"] as? String ?? "", title: info["Name"] as? String ?? "",
                      artist: info["Artist"] as? String ?? "", duration: (info["Duration"] as? Double ?? 0) / 1000)
        if playing, let old, let track, old.id != track.id, !track.title.isEmpty { Peek.shared.show(.song(title: track.title, artist: track.artist)) }
        refresh()
    }

    private func clear() {
        refreshing?.cancel()
        (playing, track, artwork, artworkURL) = (false, nil, nil, "")
    }

    /// Reads the player. Never triggers the permission prompt; `connect` does.
    func refresh() {
        #if DEBUG
        if Demo.active { return }
        #endif
        guard let script else { return }
        refreshing?.cancel()
        refreshing = Task {
            let result = await run { () -> (OSStatus, SpotifyScript.Snapshot?) in
                let status = script.permission(ask: false)
                guard status == noErr else { return (status, nil) }
                do { return (noErr, try script.snapshot()) } catch { return (1, nil) }
            }
            guard !Task.isCancelled else { return }
            apply(status: result.0)
            guard result.0 == noErr else { return }
            guard let now = result.1 else { return clear() }
            playing = now.playing
            setPosition(now.position)
            if track != now.track { track = now.track }
            await loadArtwork(now.artworkURL)
        }
    }

    /// The user asked to connect: this is the one place that may show the macOS prompt.
    func connect() {
        guard let script else { return }
        Task {
            apply(status: await run { script.permission(ask: true) })
            refresh()
        }
    }

    private func apply(status: OSStatus) {
        switch status {
        case noErr: access = .granted
        case OSStatus(errAEEventNotPermitted): access = .denied
        case -1744: access = .unknown // errAEEventWouldRequireUserConsent
        default: break // Spotify was busy or quitting; keep what we knew.
        }
    }

    private func loadArtwork(_ address: String) async {
        guard address != artworkURL || artwork == nil else { return }
        artworkURL = address
        guard let url = URL(string: address), url.scheme == "https",
              let (data, _) = try? await URLSession.shared.data(from: url), let image = NSImage(data: data) else {
            if artworkURL == address, !Task.isCancelled { artwork = nil }
            return
        }
        if artworkURL == address { artwork = image }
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
    func previous() { perform { try $0.command("Prev") } }

    private func perform(_ work: @escaping @Sendable (SpotifyScript) throws -> Void) {
        guard let script else { return }
        Task { if await run({ (try? work(script)) == nil }) { refresh() } }
    }

    private func run<T: Sendable>(_ work: @escaping @Sendable () -> T) async -> T {
        await withCheckedContinuation { c in queue.async { c.resume(returning: work()) } }
    }
}
