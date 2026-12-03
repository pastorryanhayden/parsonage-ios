import Foundation

enum CalendarDates {
    static let utc = TimeZone(secondsFromGMT: 0)!

    static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = utc
        calendar.firstWeekday = 1
        return calendar
    }

    static func key(_ date: Date, in timezone: TimeZone = utc) -> String {
        var format = Date.ISO8601FormatStyle(timeZone: timezone)
        format = format.year().month().day().dateSeparator(.dash)
        return date.formatted(format)
    }

    static func date(_ key: String) -> Date? {
        try? Date.ISO8601FormatStyle(timeZone: utc).year().month().day().dateSeparator(.dash).parse(key)
    }

    static func label(_ date: Date, _ style: Date.FormatStyle) -> String {
        var style = style
        style.timeZone = utc
        return date.formatted(style)
    }

    static func add(_ value: Int, _ component: Calendar.Component, to date: Date) -> Date {
        calendar.date(byAdding: component, value: value, to: date) ?? date
    }

    static func monthStart(_ date: Date) -> Date {
        calendar.dateInterval(of: .month, for: date)?.start ?? date
    }

    static func monthGrid(_ month: Date) -> [Date] {
        let start = monthStart(month)
        let preceding = (calendar.component(.weekday, from: start) - calendar.firstWeekday + 7) % 7
        let days = calendar.range(of: .day, in: .month, for: start)?.count ?? 31
        let first = add(-preceding, .day, to: start)
        let gridCount = ((preceding + days + 6) / 7) * 7
        return (0..<gridCount).map { add($0, .day, to: first) }
    }
}
