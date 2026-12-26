import AppKit
import IOKit.pwr_mgt
import Observation
import SwiftUI

/// Stops the display and the Mac from sleeping when idle. macOS lifts it by itself if Smidge quits.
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
                                             "Smidge is keeping this Mac awake" as CFString, &assertion) == kIOReturnSuccess
        }
    }
}

/// One line that slides out under the closed notch for a moment.
@Observable final class Peek {
    static let shared = Peek()
    enum Content: Hashable {
        case song(title: String, artist: String), color(hex: String, Color), note(icon: String, title: String, detail: String)
        var isNote: Bool { if case .note = self { true } else { false } }
        var height: CGFloat { isNote ? 48 : 28 }
    }
    private(set) var content: Content?
    @ObservationIgnored private var hiding: Task<Void, Never>?

    func show(_ content: Content, for seconds: Double = 2.6) {
        // A song that happens to change must not cover a message.
        if self.content?.isNote == true, !content.isNote { return }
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
            case .note(let icon, let title, let detail):
                Image(systemName: icon).font(.system(size: 22, weight: .medium)).foregroundStyle(.white).padding(.trailing, 3)
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: title).font(.system(size: 13, weight: .semibold))
                    if !detail.isEmpty { Text(verbatim: detail).foregroundStyle(Color.secondaryText) }
                }
                Spacer(minLength: 0)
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
