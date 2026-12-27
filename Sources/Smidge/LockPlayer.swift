import AppKit
import SwiftUI

/// The song on the lock screen, just above the user picture and password.
final class LockPlayer {
    static let shared = LockPlayer()
    static let key = "lockPlayer"
    static var enabled: Bool { UserDefaults.standard.object(forKey: key) as? Bool ?? true }

    private var panel: NotchPanel?
    private var locked = false

    func start() {
        let center = DistributedNotificationCenter.default()
        for name in ["com.apple.screenIsLocked", "com.apple.screenIsUnlocked"] {
            center.addObserver(self, selector: #selector(changed), name: .init(name), object: nil, suspensionBehavior: .deliverImmediately)
        }
        NotificationCenter.default.addObserver(self, selector: #selector(place), name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }

    @objc private func changed(_ note: Notification) {
        locked = note.name.rawValue == "com.apple.screenIsLocked"
        // Nobody is looking at an open panel any more, and its camera has to go off.
        if locked { Main.delegate.controllers.forEach { $0.collapse() } }
        if locked, Self.enabled, LockSpace.shared != nil {
            Player.shared.refresh()
            show()
        } else {
            panel?.orderOut(nil)
            panel = nil // Nothing keeps running while unlocked.
        }
    }

    func show() {
        panel?.orderOut(nil)
        let panel = NotchPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.appearance = NSAppearance(named: .darkAqua) // The lock screen's own text is always white.
        let host = NotchHostingView(rootView: LockPlayerView())
        host.sizingOptions = []
        host.safeAreaRegions = []
        panel.contentView = host
        self.panel = panel
        place()
        panel.orderFrontRegardless()
        LockSpace.shared?.add(panel)
    }

    @objc private func place() {
        guard let panel, let screen = NSScreen.screens.first else { return }
        panel.setFrame(Self.frame(in: screen.frame), display: true)
    }

    /// shortcut: macOS does not say where the password field is; 250 pt clears it at the default size. Change it here if Apple moves it.
    static func frame(in screen: CGRect) -> CGRect {
        let size = CGSize(width: 620, height: 440) // the card at its widest, with lyrics beside the cover
        return CGRect(x: screen.midX - size.width / 2, y: screen.minY + 250, width: size.width, height: size.height)
    }
}

private struct LockPlayerView: View {
    private let player = Player.shared
    private let lyrics = Lyrics.shared

    var body: some View {
        Group {
            if player.showsTrack, let track = player.track { card(track) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
    }

    private func card(_ track: Player.Track) -> some View {
        HStack(spacing: 28) {
            VStack(spacing: 14) {
                cover
                PlayerView(track: track).frame(height: 94).blendMode(.plusLighter) // greys take the wallpaper's tint too
                if !lyrics.note.isEmpty {
                    Text(lyrics.note).font(.system(size: 12)).foregroundStyle(Color.secondaryText).blendMode(.plusLighter)
                }
            }
            .frame(width: 268)
            if !lyrics.lines.isEmpty {
                TimelineView(.animation(minimumInterval: 0.1, paused: !player.playing)) { context in
                    LyricsView(lines: lyrics.lines, current: Lyrics.index(lyrics.lines, at: player.position(at: context.date) + 0.25))
                }
                .id(track) // a new song starts at its own top
                .frame(width: 292, height: 376)
                .transition(.opacity)
            }
        }
        .padding(16)
        .background(WallpaperGlass())
        .foregroundStyle(Color.primaryText)
        .animation(.spring(duration: 0.5, bounce: 0.1), value: lyrics.lines.isEmpty)
        .task(id: track) { await lyrics.load(track) }
    }

    private var cover: some View {
        Group {
            if let artwork = player.artwork {
                Image(nsImage: artwork).resizable().scaledToFill()
            } else {
                Image(systemName: "music.note").font(.system(size: 72)).foregroundStyle(Color.secondaryText)
                    .frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.fill)
            }
        }
        .frame(width: 268, height: 268)
        .clipShape(.rect(cornerRadius: 14, style: .continuous))
        .accessibilityHidden(true)
    }
}

/// The words glide up as the song goes on, with the line being sung a little above the middle.
private struct LyricsView: View {
    let lines: [Lyrics.Line]
    let current: Int?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ScrollViewReader { reader in
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    ForEach(lines.indices, id: \.self) { i in
                        Group {
                            if lines[i].text.isEmpty { Image(systemName: "music.note") } else { Text(verbatim: lines[i].text) }
                        }
                        .font(.system(size: 23, weight: .bold))
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .scaleEffect(i == current ? 1 : 0.92, anchor: .leading)
                        .opacity(i == current ? 1 : 0.38)
                        .id(i)
                    }
                }
                .padding(.vertical, 170) // so the first and last line can reach the same spot
                .animation(motion, value: current)
            }
            .scrollIndicators(.hidden)
            .scrollDisabled(true)
            .onAppear { reader.scrollTo(current ?? 0, anchor: Self.spot) }
            .onChange(of: current) { withAnimation(motion) { reader.scrollTo(current ?? 0, anchor: Self.spot) } }
        }
        .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.2), .init(color: .black, location: 0.72), .init(color: .clear, location: 1)],
                             startPoint: .top, endPoint: .bottom))
    }

    private static let spot = UnitPoint(x: 0, y: 0.4)
    private var motion: Animation? { reduceMotion ? nil : .spring(duration: 0.6, bounce: 0.08) }
}

/// Blurs whatever is behind the window, so the card takes the wallpaper's colours.
private struct WallpaperGlass: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        view.state = .active // The app is never active on the lock screen.
        let radius = 30.0
        // A mask rather than a corner radius: the blur is drawn by the window server, which ignores layers.
        let mask = NSImage(size: CGSize(width: radius * 2 + 1, height: radius * 2 + 1), flipped: false) {
            NSBezierPath(roundedRect: $0, xRadius: radius, yRadius: radius).fill()
            return true
        }
        mask.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        mask.resizingMode = .stretch
        view.maskImage = mask
        return view
    }
    func updateNSView(_ view: NSView, context: Context) {}
}

/// A space above the lock screen. macOS has no public way to draw there, so this uses SkyLight's own calls.
/// shortcut: private API that a macOS update may remove; `shared` is then nil and the feature hides itself.
private struct LockSpace {
    static let shared = LockSpace()

    private let connection: Int32
    private let space: Int
    private let addWindows: @convention(c) (Int32, Int, CFArray, Int32) -> Int32

    private init?() {
        guard let library = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_NOW),
              let main = dlsym(library, "SLSMainConnectionID"), let create = dlsym(library, "SLSSpaceCreate"),
              let level = dlsym(library, "SLSSpaceSetAbsoluteLevel"), let show = dlsym(library, "SLSShowSpaces"),
              let add = dlsym(library, "SLSSpaceAddWindowsAndRemoveFromSpaces") else { return nil }
        connection = unsafeBitCast(main, to: (@convention(c) () -> Int32).self)()
        space = Int(unsafeBitCast(create, to: (@convention(c) (Int32, Int32, Int32) -> Int32).self)(connection, 1, 0))
        guard space != 0 else { return nil }
        addWindows = unsafeBitCast(add, to: (@convention(c) (Int32, Int, CFArray, Int32) -> Int32).self)
        // 400 is where Notification Center sits while the screen is locked.
        _ = unsafeBitCast(level, to: (@convention(c) (Int32, Int, Int32) -> Int32).self)(connection, space, 400)
        _ = unsafeBitCast(show, to: (@convention(c) (Int32, CFArray) -> Int32).self)(connection, [space] as CFArray)
    }

    func add(_ window: NSWindow) { _ = addWindows(connection, space, [window.windowNumber] as CFArray, 7) }
}
