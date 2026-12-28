import Foundation
import CoreGraphics
import EventKit

@MainActor
enum CalendarService {
    #if WINDOW_TESTS
    static let provider = CalendarFixture()
    #else
    static let provider = EventKitProvider()
    #endif
}

struct EventKitProvider: CalendarProviding {
    nonisolated func access() -> CalendarAccess {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess: return .full
        case .notDetermined: return .notDetermined
        case .writeOnly: return .writeOnly
        case .denied: return .denied
        case .restricted: return .restricted
        @unknown default: return .restricted
        }
    }

    // Reading has no read-only permission level on macOS 14+. This is the
    // sole request path, reached only by the explicit switch in Settings.
    func requestAccess() async throws {
        guard access() == .notDetermined || access() == .writeOnly else { return }
        let store = EKEventStore()
        _ = try await store.requestFullAccessToEvents()
    }

    func makeReader() -> any AgendaReading { EventKitReader() }
}

// EventKit's synchronous fetch and object traversal stay on this actor.
// Dropping the popover drops its reader, including the EventKit store.
private actor EventKitReader: AgendaReading {
    private var store: EKEventStore?

    func load(in interval: DateInterval, calendar: Calendar) async throws -> CalendarAgenda {
        try Task.checkCancellation()
        guard EKEventStore.authorizationStatus(for: .event) == .fullAccess else { throw CancellationError() }
        let source = store ?? EKEventStore()
        store = source
        let query = source.predicateForEvents(withStart: interval.start, end: interval.end, calendars: nil)
        let matches = source.events(matching: query)
        try Task.checkCancellation()
        guard EKEventStore.authorizationStatus(for: .event) == .fullAccess else { throw CancellationError() }
        let events: [AgendaEvent] = matches.compactMap { event in
            guard event.status != .canceled, let start = event.startDate, let end = event.endDate else { return nil }
            let title = (event.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return AgendaEvent(title: title, start: start, end: end, allDay: event.isAllDay,
                               rgb: Self.rgb(event.calendar?.cgColor))
        }
        try Task.checkCancellation()
        return CalendarAgenda(events: events, in: interval, calendar: calendar)
    }

    private static func rgb(_ color: CGColor?) -> Int? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let values = color?.converted(to: space, intent: .defaultIntent, options: nil)?.components,
              values.count >= 3 else { return nil }
        return values.prefix(3).reduce(0) { ($0 << 8) | Int((min(1, max(0, $1)) * 255).rounded()) }
    }
}
