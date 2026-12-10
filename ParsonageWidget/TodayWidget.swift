import SwiftUI
import WidgetKit

/// Today at a glance on the Home Screen: what's left on the family calendar
/// and what's planned for lunch and dinner. Tapping it opens the app to today.
struct TodayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: TodayWidgetKind.name, provider: TodayTimeline()) { entry in
            TodayWidgetView(entry: entry)
                .widgetURL(URL(string: "parsonage://today"))
        }
        .configurationDisplayName("Today")
        .description("Today's events and meals for your family.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryRectangular])
    }
}

enum TodayWidgetKind {
    static let name = "Today"
}

struct TodayWidgetEntry: TimelineEntry {
    let date: Date
    let snapshot: TodaySnapshot?
    let state: Status

    enum Status { case ready, signedOut, unavailable }

    var zone: TimeZone { snapshot?.zone ?? .current }
    var day: TodaySnapshot.Day? { snapshot?.day(containing: date) }

    /// All-day events, and timed ones that haven't ended yet.
    var remainingEvents: [TodaySnapshot.Event] {
        (day?.events ?? []).filter { event in
            event.allDay || (event.endsAt ?? event.startsAt ?? .distantFuture) > date
        }
    }

    var meals: [TodaySnapshot.Meal] { day?.meals ?? [] }
}

// MARK: - Timeline

struct TodayTimeline: TimelineProvider {
    func placeholder(in context: Context) -> TodayWidgetEntry {
        TodayWidgetEntry(date: .now, snapshot: .sample, state: .ready)
    }

    func getSnapshot(in context: Context, completion: @escaping (TodayWidgetEntry) -> Void) {
        if context.isPreview {
            completion(placeholder(in: context))
            return
        }
        Task {
            let (snapshot, state) = await TodayLoader.load()
            completion(TodayWidgetEntry(date: .now, snapshot: snapshot, state: state))
        }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<TodayWidgetEntry>) -> Void) {
        Task {
            let now = Date.now
            let (snapshot, state) = await TodayLoader.load()
            guard let snapshot, state == .ready else {
                let entry = TodayWidgetEntry(date: now, snapshot: snapshot, state: state)
                // Signed out waits for the app to ask for a reload; a failed
                // load tries again in a quarter of an hour.
                let retry: TimelineReloadPolicy = state == .signedOut ? .never : .after(now.addingTimeInterval(15 * 60))
                completion(Timeline(entries: [entry], policy: retry))
                return
            }

            // A new entry whenever an event ends (so it drops off) and at
            // midnight (so tomorrow's plan shows up), then a fresh load in
            // half an hour.
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = snapshot.zone
            let midnight = calendar.startOfDay(for: calendar.date(byAdding: .day, value: 1, to: now) ?? now)
            let endings = (snapshot.day(containing: now)?.events ?? [])
                .filter { !$0.allDay }
                .compactMap { $0.endsAt ?? $0.startsAt }
                .filter { $0 > now && $0 < midnight }
            let times = Set([now, midnight] + endings).sorted()
            let entries = times.map { TodayWidgetEntry(date: $0, snapshot: snapshot, state: .ready) }
            completion(Timeline(entries: entries, policy: .after(now.addingTimeInterval(30 * 60))))
        }
    }
}

/// Reads the sign-in the app shares through the app group, then today and
/// tomorrow from Parsonage. If Parsonage can't be reached, the last good copy
/// is used.
enum TodayLoader {
    static func load() async -> (TodaySnapshot?, TodayWidgetEntry.Status) {
        let shared: String?
        do {
            shared = try SessionKeychain.loadShared()
        } catch {
            // The keychain can be out of reach for a moment (say, right after
            // a restart, before the first unlock).
            return lastGoodCopy()
        }
        guard let token = shared else {
            SharedStore.clear()
            return (nil, .signedOut)
        }
        let api = ParsonageAPI()
        do {
            let household: Int
            if let saved = SharedStore.householdId {
                household = saved
            } else {
                guard let first = try await api.account(token: token).memberships.first?.household.id else {
                    return (nil, .unavailable)
                }
                SharedStore.householdId = first
                household = first
            }
            // No start date: Parsonage begins at the family's own today.
            let week = try await api.week(token: token, household: household, start: nil, days: 2)
            let snapshot = TodaySnapshot(week)
            SharedStore.todaySnapshot = snapshot
            return (snapshot, .ready)
        } catch let failure as APIError where failure.sessionExpired {
            SharedStore.clear()
            return (nil, .signedOut)
        } catch {
            return lastGoodCopy()
        }
    }

    private static func lastGoodCopy() -> (TodaySnapshot?, TodayWidgetEntry.Status) {
        if let saved = SharedStore.todaySnapshot, saved.day(containing: .now) != nil {
            return (saved, .ready)
        }
        return (nil, .unavailable)
    }
}

// MARK: - Views

struct TodayWidgetView: View {
    let entry: TodayWidgetEntry
    @Environment(\.widgetFamily) private var family

    static let green = Color(red: 0.11, green: 0.38, blue: 0.27)

    var body: some View {
        Group {
            switch entry.state {
            case .ready:
                switch family {
                case .accessoryRectangular: lockScreen
                case .systemSmall: small
                case .systemMedium: medium
                default: large
                }
            case .signedOut:
                message("Open Parsonage to sign in.", symbol: "person.crop.circle")
            case .unavailable:
                message("Couldn’t load today. Tap to open Parsonage.", symbol: "exclamationmark.circle")
            }
        }
        .environment(\.timeZone, entry.zone)
        .containerBackground(for: .widget) {
            if family == .accessoryRectangular { Color.clear } else { Color(.systemBackground) }
        }
    }

    // Small: the day, the next two events and dinner.
    private var small: some View {
        VStack(alignment: .leading, spacing: 6) {
            header(compact: true)
            events(limit: 2, compact: true)
            Spacer(minLength: 0)
            if let dinner = entry.meals.first(where: { $0.slot == "dinner" }) {
                MealLine(meal: dinner, compact: true)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    // Medium: events on the left, meals on the right.
    private var medium: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                header(compact: false)
                events(limit: 3, compact: false)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .leading, spacing: 6) {
                Text("Meals")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Self.green)
                meals(slots: ["lunch", "dinner"])
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }

    // Large: every event left today, then every meal.
    private var large: some View {
        VStack(alignment: .leading, spacing: 8) {
            header(compact: false)
            events(limit: 7, compact: false)
            Divider()
            Text("Meals")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Self.green)
            meals(slots: ["breakfast", "lunch", "dinner"])
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    // Lock Screen: the next event and dinner, in two lines.
    private var lockScreen: some View {
        VStack(alignment: .leading, spacing: 1) {
            if let next = entry.remainingEvents.first {
                Text(next.title).font(.headline).lineLimit(1)
                if let time = EventLine.time(next, zone: entry.zone) {
                    Text(time).lineLimit(1)
                }
            } else {
                Text("Nothing else today").font(.headline).lineLimit(1)
            }
            if let dinner = entry.meals.first(where: { $0.slot == "dinner" }) {
                Label(dinner.title, systemImage: "fork.knife").lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func header(compact: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(entry.date.formatted(dayStyle(.dateTime.weekday(.wide))))
                .font(.caption.weight(.semibold))
                .foregroundStyle(Self.green)
                .textCase(.uppercase)
            Text(entry.date.formatted(dayStyle(.dateTime.month(.abbreviated).day())))
                .font(.system(compact ? .headline : .title3, design: .serif, weight: .semibold))
        }
    }

    /// Dates in the family's time zone, like the rest of Parsonage.
    private func dayStyle(_ style: Date.FormatStyle) -> Date.FormatStyle {
        var style = style
        style.timeZone = entry.zone
        return style
    }

    @ViewBuilder
    private func events(limit: Int, compact: Bool) -> some View {
        let remaining = entry.remainingEvents
        if remaining.isEmpty {
            Text(entry.day?.events.isEmpty == false ? "Nothing else today" : "Nothing on the calendar")
                .font(.caption)
                .foregroundStyle(.secondary)
        } else {
            ForEach(Array(remaining.prefix(limit).enumerated()), id: \.offset) { _, event in
                EventLine(event: event, zone: entry.zone, compact: compact)
            }
            if remaining.count > limit {
                Text("+\(remaining.count - limit) more")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private func meals(slots: [String]) -> some View {
        let planned = entry.meals.filter { slots.contains($0.slot) }
        if planned.isEmpty {
            Text("No meals planned")
                .font(.caption)
                .foregroundStyle(.secondary)
        } else {
            ForEach(Array(planned.enumerated()), id: \.offset) { _, meal in
                MealLine(meal: meal, compact: false)
            }
        }
    }

    private func message(_ text: String, symbol: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if family != .accessoryRectangular {
                header(compact: family == .systemSmall)
                Spacer(minLength: 0)
            }
            Label(text, systemImage: symbol)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

struct EventLine: View {
    let event: TodaySnapshot.Event
    let zone: TimeZone
    let compact: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 6) {
            RoundedRectangle(cornerRadius: 1.5)
                .fill(color)
                .frame(width: 3, height: 26)
            VStack(alignment: .leading, spacing: 0) {
                Text(event.title)
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                if let time = Self.time(event, zone: zone) {
                    Text(time)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
    }

    private var color: Color {
        event.colorHex.flatMap(Color.init(todayHex:)) ?? TodayWidgetView.green
    }

    static func time(_ event: TodaySnapshot.Event, zone: TimeZone) -> String? {
        if event.allDay { return "All day" }
        guard let start = event.startsAt else { return nil }
        var style = Date.FormatStyle.dateTime.hour().minute()
        style.timeZone = zone
        if let end = event.endsAt { return "\(start.formatted(style)) – \(end.formatted(style))" }
        return start.formatted(style)
    }
}

struct MealLine: View {
    let meal: TodaySnapshot.Meal
    let compact: Bool

    private var symbol: String {
        switch meal.slot {
        case "breakfast": "sun.horizon"
        case "lunch": "sun.max"
        default: "fork.knife"
        }
    }

    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 0) {
                Text(meal.title)
                    .font(.caption.weight(.semibold))
                    .lineLimit(compact ? 1 : 2)
                if !compact {
                    Text(meal.slot.capitalized + (meal.eatingOut && meal.title != "Eating out" ? " · Eating out" : ""))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        } icon: {
            Image(systemName: symbol)
                .font(.caption)
                .foregroundStyle(TodayWidgetView.green)
        }
    }
}

extension Color {
    init?(todayHex: String) {
        let hex = todayHex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        guard hex.count == 6, let rgb = UInt32(hex, radix: 16) else { return nil }
        self.init(red: Double((rgb >> 16) & 255) / 255, green: Double((rgb >> 8) & 255) / 255, blue: Double(rgb & 255) / 255)
    }
}

extension TodaySnapshot {
    /// For the widget gallery and placeholders.
    static var sample: TodaySnapshot {
        let now = Date.now
        let key = TodaySnapshot.key(now, in: .current)
        return TodaySnapshot(timezone: TimeZone.current.identifier, fetchedAt: now, days: [
            Day(date: key, events: [
                Event(title: "Basketball practice", allDay: false, startsAt: now.addingTimeInterval(3600),
                      endsAt: now.addingTimeInterval(3 * 3600), colorHex: "#2F80ED", calendar: nil),
                Event(title: "Wednesday church", allDay: false, startsAt: now.addingTimeInterval(5 * 3600),
                      endsAt: now.addingTimeInterval(6 * 3600), colorHex: nil, calendar: "Church"),
            ], meals: [
                Meal(slot: "lunch", title: "Leftover chili", eatingOut: false),
                Meal(slot: "dinner", title: "Potato soup", eatingOut: false),
            ]),
        ])
    }
}

#Preview(as: .systemMedium) {
    TodayWidget()
} timeline: {
    TodayWidgetEntry(date: .now, snapshot: .sample, state: .ready)
}
