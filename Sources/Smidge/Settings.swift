import AppKit
import ServiceManagement
import SwiftUI

extension AppDelegate: NSMenuDelegate {
    func makeStatusItem() -> NSStatusItem {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "rectangle.topthird.inset.filled", accessibilityDescription: "Smidge")
        let menu = NSMenu()
        menu.delegate = self
        menu.addItem(withTitle: "Settings…", action: #selector(showSettings), keyEquivalent: ",").target = self
        menu.addItem(withTitle: "Launch at Login", action: #selector(toggleLogin), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Smidge", action: #selector(NSApplication.terminate), keyEquivalent: "q")
        item.menu = menu
        return item
    }

    func menuNeedsUpdate(_ menu: NSMenu) { menu.items[1].state = LoginItem.enabled ? .on : .off }

    @objc private func toggleLogin() { LoginItem.set(!LoginItem.enabled) }

    @objc func showSettings() {
        if settingsWindow == nil {
            let window = NSWindow(contentViewController: NSHostingController(rootView: SettingsView()))
            window.title = "Smidge"
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.center()
            settingsWindow = window
        }
        NSApp.activate()
        settingsWindow?.makeKeyAndOrderFront(nil)
    }
}

enum LoginItem {
    static var enabled: Bool { SMAppService.mainApp.status == .enabled }
    static func set(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch { NSApp.presentError(error) }
        if SMAppService.mainApp.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
    }
}

/// Follows the system unless the user picks one.
enum Appearance: String, CaseIterable {
    case system = "System", light = "Light", dark = "Dark"
    static let key = "appearance"

    static var current: Appearance { UserDefaults.standard.string(forKey: key).flatMap(Appearance.init) ?? .system }

    func apply() {
        NSApp.appearance = switch self {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }
}

struct SettingsView: View {
    @AppStorage(Appearance.key) private var appearance = Appearance.system
    @AppStorage(LockPlayer.key) private var lockPlayer = true
    @AppStorage(Lyrics.key) private var lyrics = false
    @State private var login = LoginItem.enabled
    @State private var claude = Agent.connected

    var body: some View {
        Form {
            Toggle("Launch at Login", isOn: $login)
                .onChange(of: login) { _, on in
                    guard on != LoginItem.enabled else { return }
                    LoginItem.set(on)
                    login = LoginItem.enabled
                }
            Toggle("Show music on the lock screen", isOn: $lockPlayer)
            Toggle(isOn: $lyrics) {
                Text("Show lyrics there too")
                Text("Sends the song and artist to lrclib.net while your Mac is locked.")
            }
            .disabled(!lockPlayer)
            Picker("Appearance", selection: $appearance) {
                ForEach(Appearance.allCases, id: \.self) { Text($0.rawValue) }
            }
            .pickerStyle(.segmented)
            .onChange(of: appearance) { appearance.apply() }
            if Agent.claudeInstalled {
                Toggle(isOn: $claude) {
                    Text("Tell me when Claude Code is done or needs me")
                    Text("Adds two hooks to Claude Code's settings.")
                }
                .onChange(of: claude) { _, on in
                    guard on != Agent.connected else { return }
                    do { try Agent.setConnected(on) } catch { NSApp.presentError(error) }
                    claude = Agent.connected
                }
            }
            SwiftUI.Section("Permissions") {
                ForEach(MusicApp.allCases, id: \.self) { app in
                    row(app.name, Player.shared.permissions[app] == .granted, pane: "Automation")
                }
                row("Calendar", CalendarStore.shared.access == .granted, pane: "Calendars")
                row("Screenshots", CGPreflightScreenCaptureAccess(), pane: "ScreenCapture")
                row("Camera", Camera.shared.access == .authorized, pane: "Camera")
                row("Clipboard", Clipboard.shared.access == .on, pane: "Pasteboard")
            }
        }
        .formStyle(.grouped)
        .fixedSize(horizontal: false, vertical: true)
        .frame(width: 380)
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in login = LoginItem.enabled }
    }

    private func row(_ name: String, _ on: Bool, pane: String) -> some View {
        LabeledContent(name) {
            Text(on ? "Allowed" : "Off")
            Button("Open Settings") { openPrivacySettings(pane) }
        }
    }
}
