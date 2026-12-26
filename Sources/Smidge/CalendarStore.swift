import AppKit
import EventKit
import Observation
import SwiftUI

@Observable final class CalendarStore {
    static let shared = CalendarStore()

    nonisolated struct Event: Identifiable, Equatable, Sendable {
        let id: String
        let title: String
        let start: Date
        let end: Date
        let allDay: Bool
        let color: Color

        func overlaps(_ day: DateInterval) -> Bool { start < day.end && (end > day.start || start >= day.start) }
    }
    enum Access { case unknown, granted, denied }

    var access = Access.unknown
    /// Today's events, all-day ones first.
    var events: [Event] = []
    var today = Calendar.current.startOfDay(for: .now)
    @ObservationIgnored private let store = EKEventStore()
    @ObservationIgnored private var loading: Task<Void, Never>?

    private init() {
        #if DEBUG
        if Demo.active { return }
        #endif
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(changed), name: .EKEventStoreChanged, object: store)
        center.addObserver(self, selector: #selector(dayChanged), name: .NSCalendarDayChanged, object: nil)
        center.addObserver(self, selector: #selector(dayChanged), name: .NSSystemTimeZoneDidChange, object: nil)
        load()
    }

    // These can arrive on any thread.
    @objc nonisolated private func changed() { Task { @MainActor in load() } }
    @objc nonisolated private func dayChanged() {
        Task { @MainActor in
            today = Calendar.current.startOfDay(for: .now)
            load()
        }
    }

    func connect() {
        Task {
            _ = try? await store.requestFullAccessToEvents()
            load()
        }
    }

    /// Today's current or next timed event, or else an all-day one.
    func next(after now: Date) -> Event? {
        let left = events.filter { $0.end > now }
        return left.first { !$0.allDay } ?? left.first
    }

    func load() {
        #if DEBUG
        if Demo.active { return }
        #endif
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess: access = .granted
        case .notDetermined: access = .unknown; return
        default: access = .denied; return
        }
        let day = Calendar.current.dateInterval(of: .day, for: today)!
        nonisolated(unsafe) let store = store // EKEventStore reads are safe from any thread.
        loading?.cancel()
        loading = Task {
            let found = await Task.detached {
                store.events(matching: store.predicateForEvents(withStart: day.start, end: day.end, calendars: nil))
                    .map { e in
                        Event(id: "\(e.calendarItemIdentifier) \(e.startDate.timeIntervalSince1970)", title: e.title ?? "", start: e.startDate,
                              end: e.endDate, allDay: e.isAllDay, color: Color(cgColor: e.calendar?.cgColor ?? CGColor(gray: 0.6, alpha: 1)))
                    }
                    .filter { $0.overlaps(day) }
                    .sorted { ($0.allDay ? 0 : 1, $0.start) < ($1.allDay ? 0 : 1, $1.start) }
            }.value
            if !Task.isCancelled { events = found }
        }
    }

    static func openCalendar() {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.iCal") else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: .init())
    }
}
