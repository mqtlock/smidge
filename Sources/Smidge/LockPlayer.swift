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
        guard LockSpace.shared != nil else { return }
        let center = DistributedNotificationCenter.default()
        for name in ["com.apple.screenIsLocked", "com.apple.screenIsUnlocked"] {
            center.addObserver(self, selector: #selector(changed), name: .init(name), object: nil, suspensionBehavior: .deliverImmediately)
        }
        NotificationCenter.default.addObserver(self, selector: #selector(place), name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }

    @objc private func changed(_ note: Notification) {
        locked = note.name.rawValue == "com.apple.screenIsLocked"
        if locked, Self.enabled {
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
        let size = CGSize(width: 300, height: 408)
        return CGRect(x: screen.midX - size.width / 2, y: screen.minY + 250, width: size.width, height: size.height)
    }
}

private struct LockPlayerView: View {
    private let player = Player.shared

    var body: some View {
        if player.showsTrack, let track = player.track {
            VStack(spacing: 14) {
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
                PlayerView(track: track).blendMode(.plusLighter) // greys take the wallpaper's tint too
            }
            .padding(16)
            .background(WallpaperGlass())
            .foregroundStyle(Color.primaryText)
        }
    }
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
