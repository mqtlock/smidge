import SwiftUI

enum Section: CaseIterable {
    case home, files, clipboard, calendar, timer, camera

    var icon: String {
        switch self {
        case .home: "house.fill"
        case .files: "tray.fill"
        case .clipboard: "list.clipboard.fill"
        case .calendar: "calendar"
        case .timer: "timer"
        case .camera: "video.fill"
        }
    }
    var name: String {
        switch self {
        case .home: "Home"
        case .files: "Files"
        case .clipboard: "Clipboard"
        case .calendar: "Calendar"
        case .timer: "Timer"
        case .camera: "Camera"
        }
    }
}

enum DropZone { case shelf, airDrop }

/// What one screen's notch is showing. Everything visible is derived from this.
@Observable final class NotchState {
    static let panelWidth: CGFloat = 480
    static let padding: CGFloat = 16
    static let airDropWidth: CGFloat = 92

    let hasNotch: Bool
    let notch: CGSize
    /// Gap above the shape: zero on a notch, a small float for the pill.
    let topInset: CGFloat
    var expanded = false { didSet { if expanded { mounted = true } } }
    /// The panel's content exists, though maybe still invisible. It is built during the hover
    /// delay so that no frame is lost to it once the shape starts moving.
    var mounted = false
    var section = Section.home
    var dropZone: DropZone?
    /// Lets the panel take the keyboard, only while a time is being typed.
    @ObservationIgnored var setTyping: (Bool) -> Void = { _ in }

    init(screen: NSScreen) {
        var usesNotch = true
        #if DEBUG
        usesNotch = !Demo.flags.contains("pill")
        #endif
        if usesNotch, let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea, screen.safeAreaInsets.top > 0 {
            hasNotch = true
            notch = CGSize(width: right.minX - left.maxX, height: screen.safeAreaInsets.top)
            topInset = 0
        } else {
            hasNotch = false
            notch = CGSize(width: 110, height: 24)
            topInset = 5
        }
    }

    /// Every section is the same height, except that Home adds a row, the clipboard grows with what it holds and the camera needs room for a face.
    var contentHeight: CGFloat {
        if section == .home { return 94 + StatsRow.height }
        if section == .camera, Camera.shared.access == .authorized { return CameraView.height + Self.padding }
        guard section == .clipboard, Clipboard.shared.access == .on else { return 94 }
        return max(94, CGFloat(Clipboard.shared.items.count) * ClipboardView.rowHeight + 16)
    }
    static let tabWidth: CGFloat = 26
    /// How many tabs fit left of the camera housing. Anything behind it cannot be seen; the rest go to its right.
    static func tabsLeft(ofNotch width: CGFloat) -> Int { Int(((panelWidth - width) / 2 - (padding - 5)) / tabWidth) }
    var headerHeight: CGFloat { max(notch.height, 32) }
    /// How far the collapsed shape reaches past each side of the notch.
    var wing: CGFloat {
        let timer = Countdown.shared.active, awake = KeepAwake.shared.on
        if timer || awake && Player.shared.playing { return notch.height + (awake ? 26 : 20) }
        return awake || Player.shared.playing ? notch.height + 4 : 0
    }

    /// Size of the black body, without the flares.
    var bodySize: CGSize {
        if expanded { return CGSize(width: Self.panelWidth, height: headerHeight + contentHeight) }
        if let peek = Peek.shared.content { return CGSize(width: notch.width + max(wing, 40) * 2, height: notch.height + peek.height) }
        return CGSize(width: notch.width + wing * 2, height: notch.height)
    }
    var flare: CGFloat {
        if !hasNotch { return -1 }
        return expanded ? 12 : wing > 0 || Peek.shared.content != nil ? 5 : 0
    }
    var radius: CGFloat { expanded ? 22 : Peek.shared.content != nil ? 16 : hasNotch ? 10 : 12 }
}
