import AppKit
import Observation
import SwiftUI

/// One countdown timer. Its time shows beside the notch while the panel is closed.
@Observable final class Countdown {
    static let shared = Countdown()
    enum Phase: Equatable { case idle, running(end: Date), paused(left: TimeInterval), finished }

    private(set) var phase = Phase.idle
    static let longest = 180 * 60
    private(set) var length = min(max(UserDefaults.standard.object(forKey: "timerSeconds") as? Int ?? 600, 1), longest) {
        didSet {
            #if DEBUG
            if Demo.active { return } // shares the real app's settings
            #endif
            UserDefaults.standard.set(length, forKey: "timerSeconds")
        }
    }
    /// Digits typed so far, filling from the right like a microwave: 1, 3, 0 is 1:30. Nil when not typing.
    private(set) var typed: String?
    @ObservationIgnored private let chime = NSSound(named: "Chime")
    @ObservationIgnored private var alarm: Task<Void, Never>?

    var active: Bool { phase != .idle }

    func left(at now: Date) -> TimeInterval {
        switch phase {
        case .idle: TimeInterval(typed.flatMap(Self.seconds) ?? length)
        case .running(let end): max(end.timeIntervalSince(now), 0)
        case .paused(let left): left
        case .finished: 0
        }
    }

    /// Whole minutes one by one up to ten, then in fives, up to three hours.
    func adjust(up: Bool) {
        endTyping()
        let step = up ? (length < 600 ? 60 : 300) : (length <= 600 ? 60 : 300)
        length = up ? min((length / step + 1) * step, Self.longest) : max(((length - 1) / step) * step, 60)
    }

    static func seconds(_ digits: String) -> Int? {
        guard let n = Int(digits) else { return nil }
        return n / 100 * 60 + n % 100
    }
    func beginTyping() { typed = "" }
    func type(_ digit: Character) {
        guard let typed, typed.count < 5, !(typed.isEmpty && digit == "0") else { return }
        self.typed = typed + String(digit)
    }
    func deleteDigit() { typed = typed.map { String($0.dropLast()) } }
    /// Keeps what was typed; nothing typed, or a zero, leaves the old length.
    func endTyping(keep: Bool = true) {
        if keep, let seconds = typed.flatMap(Self.seconds), seconds > 0 { length = min(seconds, Self.longest) }
        typed = nil
    }

    func start(now: Date = .now) {
        endTyping()
        let end = now + left(at: now)
        phase = .running(end: end)
        alarm?.cancel()
        alarm = Task {
            // The continuous clock keeps counting while the Mac sleeps.
            try? await Task.sleep(for: .seconds(end.timeIntervalSinceNow), clock: .continuous)
            guard !Task.isCancelled else { return }
            phase = .finished
            chime?.play()
        }
    }
    func pause(now: Date = .now) {
        alarm?.cancel()
        phase = .paused(left: left(at: now))
    }
    func reset() {
        chime?.stop()
        alarm?.cancel()
        phase = .idle
    }
}

/// Redraws once a second while the timer runs, and not at all otherwise.
struct CountdownText: View {
    private let countdown = Countdown.shared

    var body: some View {
        if case .running(let end) = countdown.phase {
            // Ticks are lined up with the end, so the last second is a full one.
            TimelineView(.periodic(from: end - 4 * 3600, by: 1)) { text(countdown.left(at: $0.date)) }
        } else {
            text(countdown.left(at: .now))
        }
    }
    private func text(_ left: TimeInterval) -> some View {
        let s = Int(left.rounded(.up))
        return Text(verbatim: "\(s / 60):" + (s % 60 < 10 ? "0" : "") + "\(s % 60)").monospacedDigit().lineLimit(1).fixedSize()
    }
}

struct TimerView: View {
    let state: NotchState
    private let countdown = Countdown.shared
    @State private var hoverDigits = false

    var body: some View {
        HStack(spacing: 0) {
            HStack(spacing: 6) {
                if !countdown.active { step("minus", "Less time", up: false) }
                if countdown.active {
                    CountdownText().font(.system(size: 38, weight: .light))
                } else {
                    Button { countdown.beginTyping(); state.setTyping(true) } label: {
                        CountdownText()
                            .font(.system(size: 38, weight: .light))
                            .foregroundStyle(countdown.typed == "" ? Color.secondaryText : .primaryText)
                            .frame(width: 132, height: 50)
                            .background(countdown.typed != nil ? Color.fillActive : hoverDigits ? .fill : .clear, in: .rect(cornerRadius: 12, style: .continuous))
                            .contentShape(.rect)
                    }
                    .buttonStyle(PressStyle())
                    .onHover { hoverDigits = $0 }
                    .accessibilityHint("Type a time")
                }
                if !countdown.active { step("plus", "More time", up: true) }
            }
            Spacer(minLength: 0)
            HStack(spacing: 8) {
                switch countdown.phase {
                case .idle:
                    button("Start", primary: true) { countdown.start(); state.setTyping(false) }
                case .running:
                    button("Cancel") { countdown.reset() }
                    button("Pause", primary: true) { countdown.pause() }
                case .paused:
                    button("Cancel") { countdown.reset() }
                    button("Resume", primary: true) { countdown.start() }
                case .finished:
                    button("Done", primary: true) { countdown.reset() }
                }
            }
        }
        .padding(.leading, countdown.active ? 6 : 0)
        .padding(.horizontal, NotchState.padding)
        .padding(.bottom, 10)
        .frame(maxHeight: .infinity)
    }

    private func step(_ icon: String, _ label: String, up: Bool) -> some View {
        Button { countdown.adjust(up: up); state.setTyping(false) } label: {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .semibold))
                .frame(width: 28, height: 28)
                .background(Color.fill, in: .circle)
                .contentShape(.circle)
        }
        .buttonStyle(PressStyle())
        .buttonRepeatBehavior(.enabled)
        .accessibilityLabel(label)
    }

    private func button(_ title: String, primary: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(primary ? Color.panel : .primaryText)
                .frame(width: 76, height: 30)
                .background(primary ? Color.primaryText : .fillActive, in: .capsule)
                .contentShape(.capsule)
        }
        .buttonStyle(PressStyle())
    }
}
