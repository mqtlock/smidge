import SwiftUI

extension Color {
    static let panel = gray(dark: 0, light: 1)
    static let primaryText = gray(dark: 1, light: 0.1)
    static let secondaryText = gray(dark: 0.58, light: 0.43)
    static let tertiaryText = gray(dark: 0.4, light: 0.6)
    static let fill = gray(dark: 0.11, light: 0.945)
    static let fillActive = gray(dark: 0.2, light: 0.87)

    private static func gray(dark: CGFloat, light: CGFloat) -> Color {
        Color(nsColor: NSColor(name: nil) { NSColor(white: $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light, alpha: 1) })
    }
}

struct RootView: View {
    let state: NotchState
    private let player = Player.shared
    private let countdown = Countdown.shared
    private let awake = KeepAwake.shared
    private let peek = Peek.shared
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion

    private var reduceMotion: Bool {
        #if DEBUG
        if Demo.flags.contains("reducemotion") { return true }
        #endif
        return systemReduceMotion
    }

    var body: some View {
        let playing = player.playing
        let size = state.bodySize
        let flare = state.flare
        let shape = NotchShape(flare: flare, radius: state.radius)

        ZStack(alignment: .top) {
            // Closed, it has to match the notch, so only the open panel can be light.
            state.expanded ? Color.panel : .black
            if state.mounted {
                PanelView(state: state)
                    .frame(width: NotchState.panelWidth, height: state.headerHeight + state.contentHeight, alignment: .top)
                    .scaleEffect(state.expanded || reduceMotion ? 1 : 0.9, anchor: .top)
                    .animation(reduceMotion ? nil : spring, value: state.expanded)
                    .opacity(state.expanded ? 1 : 0)
                    .animation(state.expanded ? .easeOut(duration: 0.26).delay(0.09) : .easeOut(duration: 0.13), value: state.expanded)
                    .allowsHitTesting(state.expanded)
                    .accessibilityHidden(!state.expanded)
            }
            if state.wing > 0, !state.expanded {
                HStack(spacing: 0) {
                    HStack(spacing: Self.awakeGap) {
                        if playing {
                            Color.clear.frame(width: smallArt) // the artwork below sits here
                        } else if countdown.active {
                            Image(systemName: "timer").font(.system(size: 13, weight: .medium))
                        }
                        if awake.on {
                            Image(systemName: "cup.and.saucer.fill").font(.system(size: 11)).frame(width: Self.awakeWidth)
                        }
                    }
                    .frame(width: state.wing)
                    Spacer(minLength: 0)
                    Group {
                        if countdown.active {
                            CountdownText().font(.system(size: 12, weight: .medium))
                        } else if playing {
                            AudioBars(animated: !reduceMotion).frame(width: 15, height: 12)
                        }
                    }
                    .frame(width: state.wing)
                }
                .foregroundStyle(.white)
                .frame(width: state.notch.width + state.wing * 2, height: state.notch.height)
                    .transition(.asymmetric(insertion: .opacity.animation(.easeOut(duration: 0.2).delay(0.12)),
                                            removal: .opacity.animation(.easeOut(duration: 0.08))))
            }
            if let content = peek.content, !state.expanded {
                PeekView(content: content)
                    .environment(\.colorScheme, .dark)
                    .padding(.horizontal, 16)
                    .frame(width: size.width, height: content.height - 4)
                    .padding(.top, state.notch.height)
                    .id(content)
                    .transition(.asymmetric(insertion: .opacity.animation(.easeOut(duration: 0.25).delay(0.12)),
                                            removal: .opacity.animation(.easeOut(duration: 0.12))))
            }
            artwork(playing: playing, width: size.width)
                .environment(\.colorScheme, state.expanded ? colorScheme : .dark)
        }
        .frame(width: size.width + max(flare, 0) * 2, height: size.height, alignment: .top)
        .clipShape(shape)
        .contentShape(shape)
        .overlay {
            // A white panel needs an edge against white windows.
            shape.stroke(.black.opacity(state.expanded && colorScheme == .light ? 0.14 : 0), lineWidth: 0.5).allowsHitTesting(false)
        }
        // Reduce Motion: a new identity cross-fades between sizes instead of morphing.
        .id(reduceMotion ? "\(size)" : "")
        .transition(.opacity)
        .padding(.top, state.topInset)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(reduceMotion ? .easeInOut(duration: 0.18) : spring, value: size)
        .ignoresSafeArea()
    }

    /// One spring for everything that moves. Opening settles softly; closing has no bounce.
    private var spring: Animation {
        state.expanded || peek.content != nil ? .spring(duration: 0.48, bounce: 0.12) : .spring(duration: 0.4, bounce: 0)
    }

    private static let awakeGap: CGFloat = 6, awakeWidth: CGFloat = 16
    private var smallArt: CGFloat { (state.notch.height * 0.62).rounded() }

    /// The same image grows from the collapsed wing into the player.
    @ViewBuilder private func artwork(playing: Bool, width: CGFloat) -> some View {
        let open = state.expanded
        let small = smallArt, group = small + (awake.on ? Self.awakeGap + Self.awakeWidth : 0)
        let start = peek.content != nil ? max(40 - state.wing, 0) : 0 // a peek may be wider than the wings
        let side = open ? HomeView.artSize : small
        let inset = open ? NotchState.padding : start + (state.wing - group) / 2
        let visible = open ? state.section == .home && player.showsTrack : playing
        ArtworkView(image: player.artwork, radius: open ? 12 : 5)
            .frame(width: side, height: side)
            .padding(.leading, inset)
            .padding(.top, open ? state.headerHeight + HomeView.topPadding : (state.notch.height - small) / 2)
            .frame(width: width, alignment: .leading)
            .opacity(visible ? 1 : 0)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

struct ArtworkView: View {
    let image: NSImage?
    let radius: CGFloat

    var body: some View {
        Color.fill
            .overlay {
                if let image {
                    Image(nsImage: image).resizable().scaledToFill()
                } else {
                    GeometryReader { g in
                        Image(systemName: "music.note")
                            .font(.system(size: g.size.width * 0.4))
                            .foregroundStyle(Color.secondaryText)
                            .frame(width: g.size.width, height: g.size.height)
                    }
                }
            }
            .clipShape(.rect(cornerRadius: radius, style: .continuous))
    }
}

/// Core Animation runs these in the render server, so they cost the app no CPU.
struct AudioBars: NSViewRepresentable {
    let animated: Bool

    func makeNSView(context: Context) -> BarsView { BarsView(animated: animated) }
    func updateNSView(_ view: BarsView, context: Context) {}

    final class BarsView: NSView {
        private let animated: Bool
        private let bars = (0..<4).map { _ in CALayer() }

        init(animated: Bool) {
            self.animated = animated
            super.init(frame: .zero)
            wantsLayer = true
            for bar in bars {
                bar.backgroundColor = NSColor(white: 1, alpha: 0.85).cgColor
                bar.cornerRadius = 1.25
                layer?.addSublayer(bar)
            }
        }
        required init?(coder: NSCoder) { fatalError() }

        override func layout() {
            super.layout()
            for (i, bar) in bars.enumerated() {
                let rest: CGFloat = [0.5, 0.9, 0.65, 0.4][i]
                bar.bounds = CGRect(x: 0, y: 0, width: 2.5, height: bounds.height)
                bar.position = CGPoint(x: 1.25 + CGFloat(i) * (bounds.width - 2.5) / 3, y: bounds.midY)
                bar.transform = CATransform3DMakeScale(1, rest, 1)
            }
            start()
        }
        // Layer animations are dropped when the view leaves a window.
        override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); needsLayout = true }

        private func start() {
            guard animated, window != nil else { return }
            for (i, bar) in bars.enumerated() where bar.animation(forKey: "level") == nil {
                let a = CAKeyframeAnimation(keyPath: "transform.scale.y")
                a.values = [[0.35, 0.8, 0.45, 0.95, 0.35], [0.9, 0.4, 1, 0.55, 0.9], [0.5, 1, 0.35, 0.75, 0.5], [0.8, 0.3, 0.7, 0.4, 0.8]][i]
                a.duration = [1.5, 1.25, 1.7, 1.4][i]
                a.calculationMode = .cubic
                a.repeatCount = .infinity
                a.preferredFrameRateRange = CAFrameRateRange(minimum: 15, maximum: 30, preferred: 30)
                bar.add(a, forKey: "level")
            }
        }
    }
}

struct PanelView: View {
    @Bindable var state: NotchState

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                let left = state.hasNotch ? NotchState.tabsLeft(ofNotch: state.notch.width) : Section.allCases.count
                tabs(Section.allCases.prefix(left))
                    .frame(width: state.hasNotch ? (NotchState.panelWidth + state.notch.width) / 2 - (NotchState.padding - 5) + 4 : nil, alignment: .leading)
                tabs(Section.allCases.dropFirst(left))
                Spacer()
                HeaderAccessory(section: state.section)
            }
            .padding(.leading, NotchState.padding - 5)
            .padding(.trailing, NotchState.padding)
            .frame(height: state.headerHeight)

            Group {
                switch state.section {
                case .home: HomeView(state: state)
                case .files: FilesView(state: state)
                case .clipboard: ClipboardView()
                case .calendar: CalendarView()
                case .timer: TimerView(state: state)
                case .camera: CameraView(state: state)
                }
            }
            .frame(height: state.contentHeight, alignment: .top)
            .transition(.opacity.animation(.easeOut(duration: 0.16)))
        }
        .foregroundStyle(Color.primaryText)
        .animation(.easeOut(duration: 0.16), value: state.section)
    }

    private func tabs(_ sections: ArraySlice<Section>) -> some View {
        HStack(spacing: 0) {
            ForEach(sections, id: \.self) { section in
                IconButton(icon: section.icon, label: section.name, selected: state.section == section) {
                    state.section = section
                    if section == .home { Player.shared.refresh() }
                }
            }
        }
    }
}

struct IconButton: View {
    let icon: String
    let label: String
    var selected = false
    var size: CGFloat = 13
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: size, weight: .medium))
                .foregroundStyle(selected || hover ? Color.primaryText : .tertiaryText)
                .frame(width: NotchState.tabWidth, height: 28)
                .contentShape(.rect)
        }
        .buttonStyle(PressStyle())
        .onHover { hover = $0 }
        .accessibilityLabel(label)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.5 : 1)
    }
}

/// Short state for a feature that is waiting for, or was refused, a permission.
struct AccessView: View {
    let icon: String
    let text: String
    let button: String
    let action: () -> Void

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: icon).font(.system(size: 17)).foregroundStyle(Color.secondaryText)
            Text(text).font(.system(size: 12)).foregroundStyle(Color.secondaryText)
            Button(action: action) {
                Text(button)
                    .font(.system(size: 12, weight: .medium))
                    .padding(.horizontal, 12).frame(height: 24)
                    .background(Color.fillActive, in: .capsule)
                    .contentShape(.capsule)
            }
            .buttonStyle(PressStyle())
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

func openPrivacySettings(_ pane: String) {
    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_\(pane)")!)
}
