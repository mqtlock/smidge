import SwiftUI

struct HomeView: View {
    static let artSize: CGFloat = 74
    /// Down to the artwork, which RootView draws.
    static let topPadding: CGFloat = 5 + StatsRow.height

    let state: NotchState
    private let player = Player.shared

    var body: some View {
        HStack(spacing: 18) {
            Group {
                if player.running.isEmpty {
                    idle("Not Playing")
                } else if player.access == .denied {
                    AccessView(icon: "music.note", text: "\(player.app.name) is off", button: "Open Settings") { openPrivacySettings("Automation") }
                } else if player.access == .unknown {
                    AccessView(icon: "music.note", text: player.app.name, button: "Connect") { player.connect() }
                } else if let track = player.track {
                    PlayerView(track: track).padding(.leading, Self.artSize + 12)
                } else {
                    idle("Not Playing")
                }
            }
            .frame(maxWidth: .infinity)
            NextEventView(state: state).frame(width: 122)
        }
        .frame(height: Self.artSize)
        .padding(.top, Self.topPadding)
        .overlay(alignment: .top) { StatsRow().padding(.top, 3) }
        .padding(.horizontal, NotchState.padding)
    }

    private func idle(_ text: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "music.note")
                .font(.system(size: 24))
                .foregroundStyle(Color.tertiaryText)
                .frame(width: Self.artSize, height: Self.artSize)
                .background(Color.fill, in: .rect(cornerRadius: 12, style: .continuous))
            Text(text).font(.system(size: 14, weight: .medium)).foregroundStyle(Color.secondaryText)
            Spacer(minLength: 0)
        }
    }
}

private struct PlayerView: View {
    let track: Player.Track
    private let player = Player.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(track.title).font(.system(size: 14, weight: .semibold))
            Text(track.artist).font(.system(size: 12)).foregroundStyle(Color.secondaryText)
            Spacer(minLength: 0)
            Scrubber(duration: track.duration)
            Spacer(minLength: 0)
            HStack(spacing: 14) {
                control("backward.fill", "Previous", 14) { player.previous() }
                control(player.playing ? "pause.fill" : "play.fill", player.playing ? "Pause" : "Play", 19) { player.playPause() }
                control("forward.fill", "Next", 14) { player.next() }
            }
            .frame(maxWidth: .infinity)
        }
        .lineLimit(1)
        .truncationMode(.tail)
    }

    private func control(_ icon: String, _ label: String, _ size: CGFloat, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: size))
                .contentTransition(.symbolEffect(.replace.offUp))
                .frame(width: 34, height: 24)
                .contentShape(.rect)
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(label)
    }
}

private struct Scrubber: View {
    let duration: Double
    private let player = Player.shared
    @State private var dragging: Double?
    @State private var hover = false

    var body: some View {
        TimelineView(.animation(minimumInterval: 0.5, paused: !player.playing)) { context in
            let position = dragging ?? player.position(at: context.date)
            HStack(spacing: 8) {
                time(position).frame(minWidth: 28, alignment: .leading)
                GeometryReader { g in
                    let fraction = duration > 0 ? position / duration : 0
                    ZStack(alignment: .leading) {
                        Color.fillActive
                        Color.primaryText.frame(width: g.size.width * fraction)
                    }
                    .frame(height: active ? 7 : 4)
                    .clipShape(.capsule)
                    .frame(maxHeight: .infinity)
                    .contentShape(.rect)
                    .gesture(DragGesture(minimumDistance: 0)
                        .onChanged { dragging = min(max($0.location.x / g.size.width, 0), 1) * duration }
                        .onEnded { _ in
                            if let dragging { player.seek(to: dragging) }
                            dragging = nil
                        })
                }
                .frame(height: 16)
                .onHover { hover = $0 }
                time(duration - position, prefix: "−").frame(minWidth: 34, alignment: .trailing)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Position")
            .accessibilityValue(clock(position))
            .accessibilityAdjustableAction { player.seek(to: min(max(position + ($0 == .increment ? 10 : -10), 0), duration)) }
        }
        .animation(.easeOut(duration: 0.15), value: active)
    }

    private var active: Bool { hover || dragging != nil }

    private func time(_ seconds: Double, prefix: String = "") -> some View {
        Text(prefix + clock(seconds)).font(.system(size: 10.5).monospacedDigit()).foregroundStyle(Color.secondaryText).fixedSize()
    }
    private func clock(_ seconds: Double) -> String {
        Duration.seconds(max(seconds, 0).rounded(.down)).formatted(.time(pattern: seconds >= 3600 ? .hourMinuteSecond : .minuteSecond))
    }
}
