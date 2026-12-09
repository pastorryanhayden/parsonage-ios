import Foundation

/// What the app and the Today widget share through the Parsonage app group:
/// which family the widget shows, and the widget's last good copy of today.
enum SharedStore {
    static let appGroup = "group.com.haydenindustries.parsonage"

    private static var defaults: UserDefaults? { UserDefaults(suiteName: appGroup) }
    private static let householdKey = "widget.householdId"
    private static let snapshotKey = "widget.todaySnapshot"

    /// The family showing in the app, so the widget shows the same one.
    static var householdId: Int? {
        get { defaults?.object(forKey: householdKey) as? Int }
        set {
            if let newValue { defaults?.set(newValue, forKey: householdKey) }
            else { defaults?.removeObject(forKey: householdKey) }
        }
    }

    static var todaySnapshot: TodaySnapshot? {
        get {
            guard let data = defaults?.data(forKey: snapshotKey) else { return nil }
            return try? JSONDecoder().decode(TodaySnapshot.self, from: data)
        }
        set {
            if let newValue, let data = try? JSONEncoder().encode(newValue) {
                defaults?.set(data, forKey: snapshotKey)
            } else {
                defaults?.removeObject(forKey: snapshotKey)
            }
        }
    }

    /// On sign-out, so the widget doesn't keep showing the family's day.
    static func clear() {
        householdId = nil
        todaySnapshot = nil
    }
}

/// The few things the Today widget shows, for today and tomorrow, kept small
/// so it can be saved for when the widget can't reach Parsonage.
struct TodaySnapshot: Codable {
    let timezone: String
    let fetchedAt: Date
    let days: [Day]

    struct Day: Codable {
        let date: String
        let events: [Event]
        let meals: [Meal]
    }

    struct Event: Codable, Hashable {
        let title: String
        let allDay: Bool
        let startsAt: Date?
        let endsAt: Date?
        let colorHex: String?
        let calendar: String?
    }

    struct Meal: Codable, Hashable {
        let slot: String
        let title: String
        let eatingOut: Bool
    }

    var zone: TimeZone { TimeZone(identifier: timezone) ?? .current }

    func day(containing date: Date) -> Day? {
        days.first { $0.date == Self.key(date, in: zone) }
    }

    static func key(_ date: Date, in zone: TimeZone) -> String {
        date.formatted(Date.ISO8601FormatStyle(timeZone: zone).year().month().day().dateSeparator(.dash))
    }
}

extension TodaySnapshot {
    init(_ week: FamilyWeek, fetchedAt: Date = .now) {
        self.init(timezone: week.timezone, fetchedAt: fetchedAt, days: week.days.map { day in
            Day(
                date: day.date,
                events: day.events.map {
                    Event(title: $0.title, allDay: $0.allDay, startsAt: $0.startsAt, endsAt: $0.endsAt,
                          colorHex: $0.colors.first, calendar: $0.calendar)
                },
                meals: FamilyWeek.Meal.Slot.allCases.compactMap { slot in
                    day.meals.first { $0.meal == slot }.map {
                        Meal(slot: slot.rawValue, title: $0.title, eatingOut: $0.kind == "out")
                    }
                }
            )
        })
    }
}
