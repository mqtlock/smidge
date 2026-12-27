import AppKit

/// Two fingers sideways over the notch: left for the next song, right for the previous one.
struct Swipe {
    private var x = 0.0, y = 0.0, done = false

    mutating func handle(_ event: NSEvent) {
        // A mouse wheel has no phase, and the glide after lifting the fingers is not part of the swipe.
        guard event.momentumPhase.isEmpty, !event.phase.isEmpty else { return }
        let sign = event.isDirectionInvertedFromDevice ? 1.0 : -1.0
        guard let step = add(x: event.scrollingDeltaX * sign, y: event.scrollingDeltaY, began: event.phase.contains(.began)) else { return }
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        if step > 0 { Player.shared.next() } else { Player.shared.previous() }
    }

    /// +1 for next, -1 for previous, at most once per swipe.
    mutating func add(x dx: Double, y dy: Double, began: Bool) -> Int? {
        if began { self = Swipe() }
        x += dx
        y += dy
        guard !done, abs(x) > 40, abs(x) > abs(y) * 2 else { return nil }
        done = true
        return x < 0 ? 1 : -1
    }
}
