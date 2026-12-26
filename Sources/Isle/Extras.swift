import AppKit
import IOKit.pwr_mgt
import Observation
import SwiftUI

/// Stops the display and the Mac from sleeping when idle. macOS lifts it by itself if Isle quits.
@Observable final class KeepAwake {
    static let shared = KeepAwake()
    private(set) var on = false
    @ObservationIgnored private var assertion = IOPMAssertionID(0)

    func toggle() {
        if on {
            IOPMAssertionRelease(assertion)
            on = false
        } else {
            on = IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                             "Isle is keeping this Mac awake" as CFString, &assertion) == kIOReturnSuccess
        }
    }
}

/// One line that slides out under the closed notch for a moment.
@Observable final class Peek {
    static let shared = Peek()
    enum Content: Hashable { case song(title: String, artist: String), color(hex: String, Color) }
    private(set) var content: Content?
    @ObservationIgnored private var hiding: Task<Void, Never>?

    func show(_ content: Content, for seconds: Double = 2.6) {
        self.content = content
        hiding?.cancel()
        hiding = Task {
            try? await Task.sleep(for: .seconds(seconds))
            if !Task.isCancelled { self.content = nil }
        }
    }
}

struct PeekView: View {
    let content: Peek.Content

    var body: some View {
        HStack(spacing: 7) {
            switch content {
            case .song(let title, let artist):
                // One text, so a long title pushes the artist out cleanly.
                Text("\(Text(verbatim: title).fontWeight(.semibold))  \(Text(verbatim: artist).foregroundStyle(Color.secondaryText))")
            case .color(let hex, let color):
                Circle().fill(color).frame(width: 13, height: 13)
                Text(hex).fontWeight(.medium).monospaced()
            }
        }
        .font(.system(size: 12))
        .foregroundStyle(.white)
        .lineLimit(1)
    }
}

/// The system's own magnifier, which needs no permission.
enum ColorPicker {
    private(set) static var active = false

    static func pick() {
        guard !active else { return }
        active = true
        Main.delegate.controllers.forEach { $0.collapse() }
        Task {
            let color = await NSColorSampler().sample()
            active = false
            guard let color, let hex = hex(color) else { return }
            Clipboard.shared.copy(hex)
            Peek.shared.show(.color(hex: hex, Color(nsColor: color)))
        }
    }

    static func hex(_ color: NSColor) -> String? {
        guard let c = color.usingColorSpace(.sRGB) else { return nil }
        let parts = [c.redComponent, c.greenComponent, c.blueComponent].map { Int((min(max($0, 0), 1) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", parts[0], parts[1], parts[2])
    }
}
