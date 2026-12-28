import Foundation

/// A month of civil dates. Navigation always starts on the first of a
/// month so a step from March 31 cannot skip February or drift with DST.
struct CalendarMonth {
    struct Day: Equatable {
        let number: Int
        let inMonth: Bool
        let today: Bool
    }

    let start: Date
    let title: String
    let weekdays: [String]
    let days: [Day]
    let isCurrent: Bool
    var rows: Int { days.count / 7 }
    let calendar: Calendar
    private let leading: Int

    init?(containing date: Date, today: Date, locale: Locale, calendar: Calendar = .current) {
        guard let interval = calendar.dateInterval(of: .month, for: date),
              let range = calendar.range(of: .day, in: .month, for: date) else { return nil }
        self.calendar = calendar
        start = interval.start
        isCurrent = today >= interval.start && today < interval.end

        // Label the calendar in Apsio's language. Changing language must not
        // change the user's first weekday, time zone or calendar system.
        var localized = calendar
        localized.locale = locale
        let month = calendar.component(.month, from: date) - 1
        let names = localized.standaloneMonthSymbols
        guard names.indices.contains(month) else { return nil }
        title = names[month].capitalized(with: locale) + " " + String(calendar.component(.year, from: date))
        let labels = localized.shortStandaloneWeekdaySymbols
        guard labels.count == 7 else { return nil }
        weekdays = (0..<7).map { offset in
            labels[(calendar.firstWeekday - 1 + offset) % 7]
                .trimmingCharacters(in: CharacterSet(charactersIn: "."))
        }

        let leading = (calendar.component(.weekday, from: interval.start) - calendar.firstWeekday + 7) % 7
        self.leading = leading
        let count = ((leading + range.count + 6) / 7) * 7
        let currentDay = isCurrent ? calendar.component(.day, from: today) : nil
        guard let yesterday = calendar.date(byAdding: .day, value: -1, to: interval.start) else { return nil }
        let previousLength = calendar.component(.day, from: yesterday)
        days = (0..<count).map { index in
            let n = index - leading + 1
            if n < 1 { return Day(number: previousLength + n, inMonth: false, today: false) }
            if n > range.count { return Day(number: n - range.count, inMonth: false, today: false) }
            return Day(number: n, inMonth: true, today: n == currentDay)
        }
    }

    func shifted(by months: Int) -> Date? {
        calendar.date(byAdding: .month, value: months, to: start)
    }

    // Only the interactive popover needs date values for the adjacent months.
    // A civil day can be shorter or longer than 24 hours.
    func date(at index: Int) -> Date? {
        guard days.indices.contains(index),
              let date = calendar.date(byAdding: .day, value: index - leading, to: start)
        else { return nil }
        return calendar.startOfDay(for: date)
    }

    var visibleInterval: DateInterval? {
        guard let first = date(at: 0), let last = date(at: days.count - 1),
              let end = calendar.dateInterval(of: .day, for: last)?.end else { return nil }
        return DateInterval(start: first, end: end)
    }
}
