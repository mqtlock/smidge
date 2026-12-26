import SwiftUI

struct CalendarView: View {
    private let store = CalendarStore.shared

    var body: some View {
        Group {
            switch store.access {
            case .unknown: AccessView(icon: "calendar", text: "Calendar", button: "Connect") { store.connect() }
            case .denied: AccessView(icon: "calendar", text: "Calendar is off", button: "Open Settings") { openPrivacySettings("Calendars") }
            case .granted: today
            }
        }
        .padding(.horizontal, NotchState.padding)
    }

    private var today: some View {
        HStack(spacing: 18) {
            VStack(spacing: 0) {
                Text(store.today.formatted(.dateTime.weekday(.abbreviated)))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Color.secondaryText)
                Text(store.today.formatted(.dateTime.day())).font(.system(size: 38, weight: .light))
            }
            .frame(width: 56)
            .padding(.bottom, 12)
            if store.events.isEmpty {
                Text("No Events")
                    .font(.system(size: 13))
                    .foregroundStyle(Color.secondaryText)
                    .padding(.bottom, 12)
                    .frame(maxWidth: .infinity)
            } else {
                ScrollView {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: 2), spacing: 8) {
                        ForEach(store.events) { EventRow(event: $0).opacity($0.end < .now ? 0.45 : 1) }
                    }
                    .padding(.top, 4)
                    .padding(.bottom, 12)
                }
                .scrollIndicators(.never)
            }
        }
        .frame(maxHeight: .infinity)
    }
}

struct EventRow: View {
    let event: CalendarStore.Event

    var body: some View {
        Button(action: CalendarStore.openCalendar) {
            HStack(spacing: 10) {
                Capsule().fill(event.color).frame(width: 3)
                VStack(alignment: .leading, spacing: 2) {
                    Text(event.title.isEmpty ? "New Event" : event.title).font(.system(size: 13, weight: .medium))
                    Text(time).font(.system(size: 12).monospacedDigit()).foregroundStyle(Color.secondaryText)
                }
                .lineLimit(1)
                Spacer(minLength: 0)
            }
            .fixedSize(horizontal: false, vertical: true)
            .contentShape(.rect)
        }
        .buttonStyle(PressStyle())
        .accessibilityHint("Opens Calendar")
    }

    private var time: String {
        event.allDay ? "All-day" : (event.start..<event.end).formatted(date: .omitted, time: .shortened)
    }
}

/// The home view's glance at the rest of today.
struct NextEventView: View {
    let state: NotchState
    private let store = CalendarStore.shared

    var body: some View {
        switch store.access {
        case .unknown: AccessView(icon: "calendar", text: "Calendar", button: "Connect") { store.connect() }
        case .denied: AccessView(icon: "calendar", text: "Calendar is off", button: "Open Settings") { openPrivacySettings("Calendars") }
        case .granted:
            TimelineView(.everyMinute) { context in
                if let event = store.next(after: context.date) {
                    EventRow(event: event)
                } else {
                    Button { state.section = .calendar } label: {
                        Text("No More Events")
                            .font(.system(size: 13))
                            .foregroundStyle(Color.secondaryText)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .contentShape(.rect)
                    }
                    .buttonStyle(PressStyle())
                }
            }
        }
    }
}

/// The one thing on the right of the header, when a section needs it.
struct HeaderAccessory: View {
    let section: Section
    private let awake = KeepAwake.shared
    private let clipboard = Clipboard.shared

    var body: some View {
        switch section {
        case .home:
            HStack(spacing: 0) {
                IconButton(icon: "eyedropper", label: "Pick a color") { ColorPicker.pick() }
                IconButton(icon: awake.on ? "cup.and.saucer.fill" : "cup.and.saucer", label: "Keep awake", selected: awake.on) { awake.toggle() }
            }
            .padding(.trailing, -5)
        case .files where Shelf.shared.items.count > 5: // more than fit without scrolling
            Text("\(Shelf.shared.items.count) Files").font(.system(size: 12, weight: .medium)).foregroundStyle(Color.secondaryText)
        case .clipboard where !clipboard.items.isEmpty:
            TextButton(title: "Clear") { clipboard.clear() }
        default: EmptyView()
        }
    }
}

struct TextButton: View {
    let title: String
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(hover ? Color.primaryText : .secondaryText)
                .frame(height: 28)
                .contentShape(.rect)
        }
        .buttonStyle(PressStyle())
        .onHover { hover = $0 }
    }
}
