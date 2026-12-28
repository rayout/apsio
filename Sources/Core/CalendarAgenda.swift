import Foundation
import Combine

enum CalendarAccess: Equatable, Sendable {
    case notDetermined, full, denied, restricted, writeOnly
}

// Deliberately not Codable. Neither EventKit objects nor notes, URLs, contacts
// or identifiers leave the reader. These snapshots belong to one popover.
struct AgendaEvent: Equatable, Sendable {
    let title: String
    let start: Date
    let end: Date
    let allDay: Bool
    let rgb: Int?

    func isCurrent(at now: Date) -> Bool { !allDay && start <= now && now < end }

    func timeLabel(day: Date, calendar: Calendar, strings: Strings) -> String {
        guard !allDay, let span = calendar.dateInterval(of: .day, for: day) else { return strings.text(.agendaAllDay) }
        var format = Date.FormatStyle().hour().minute().locale(Locale(identifier: strings.language.rawValue))
        format.timeZone = calendar.timeZone
        if start < span.start {
            return end >= span.end ? strings.text(.agendaAllDay) : strings.text(.agendaUntil, end.formatted(format))
        }
        let from = start.formatted(format)
        if start == end { return from }
        if end > span.end { return strings.text(.agendaFrom, from) }
        return from + " – " + end.formatted(format)
    }
}

struct AgendaDay: Equatable, Sendable {
    private(set) var events: [AgendaEvent] = []
    private(set) var dots: [Int?] = []

    mutating func add(_ event: AgendaEvent) {
        events.append(event)
        if dots.count < 3 && !dots.contains(event.rgb) { dots.append(event.rgb) }
    }
}

struct CalendarAgenda: Sendable {
    let interval: DateInterval
    private(set) var days: [Date: AgendaDay] = [:]

    init(events: [AgendaEvent], in interval: DateInterval, calendar: Calendar) {
        self.interval = interval
        let ordered = events.sorted {
            if $0.allDay != $1.allDay { return $0.allDay }
            if $0.start != $1.start { return $0.start < $1.start }
            if $0.end != $1.end { return $0.end < $1.end }
            return $0.title < $1.title
        }
        for event in ordered {
            guard event.start < interval.end, event.end >= event.start,
                  event.end > interval.start || event.start == interval.start else { continue }
            var date = calendar.startOfDay(for: max(event.start, interval.start))
            // End times are exclusive. Include a zero-duration appointment once.
            while date < interval.end && (date < event.end || date == event.start) {
                days[date, default: AgendaDay()].add(event)
                guard let next = calendar.dateInterval(of: .day, for: date)?.end, next > date else { break }
                date = next
            }
        }
    }
}

protocol AgendaReading: Sendable {
    func load(in interval: DateInterval, calendar: Calendar) async throws -> CalendarAgenda
}

@MainActor
protocol CalendarProviding {
    func access() -> CalendarAccess
    func requestAccess() async throws
    func makeReader() -> any AgendaReading
}

/// One reader per open calendar. Replacing the ticket also invalidates a
/// synchronous EventKit query that finishes after navigation or a revocation.
@MainActor
final class AgendaModel: ObservableObject {
    enum Phase {
        case inactive, loading, ready(CalendarAgenda), failed
    }

    @Published private(set) var phase: Phase = .inactive
    private let provider: any CalendarProviding
    private var reader: (any AgendaReading)?
    private var task: Task<Void, Never>?
    private var generation = 0

    init(provider: any CalendarProviding) { self.provider = provider }

    func load(_ month: CalendarMonth, coalesce: Bool = false) {
        guard provider.access() == .full, let interval = month.visibleInterval else { clear(); return }
        generation &+= 1
        let ticket = generation
        task?.cancel()
        if !coalesce { phase = .loading }
        let source = reader ?? provider.makeReader()
        reader = source
        task = Task { [weak self] in
            do {
                if coalesce { try await Task.sleep(for: .milliseconds(160)) }
                try Task.checkCancellation()
                let agenda = try await source.load(in: interval, calendar: month.calendar)
                guard let self, ticket == self.generation, !Task.isCancelled else { return }
                guard self.provider.access() == .full else { self.clear(); return }
                self.phase = .ready(agenda)
            } catch {
                guard let self, ticket == self.generation, !Task.isCancelled else { return }
                guard self.provider.access() == .full else { self.clear(); return }
                self.phase = .failed
            }
        }
    }

    func clear() {
        generation &+= 1
        task?.cancel()
        task = nil
        reader = nil
        phase = .inactive
    }
}
