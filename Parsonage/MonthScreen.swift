import SwiftUI

struct MonthScreen: View {
    let session: AppSession
    let household: Household
    private enum Mode: String, CaseIterable { case agenda = "Agenda", three = "3-Day", month = "Month" }
    @AppStorage("calendarView") private var mode = Mode.month
    @State private var focus = CalendarDates.date(CalendarDates.key(.now, in: .current)) ?? .now
    private var month: Date { CalendarDates.monthStart(focus) }
    @State private var result: FamilyWeek?
    @State private var selectedDay: FamilyWeek.Day?
    @State private var problem: String?
    @State private var loading = true
    @State private var hasLoaded = false
    /// True until someone moves off today, so the calendar follows the date
    /// when the app stays open past midnight.
    @State private var followsToday = true

    @State private var adding = false
    @State private var member: Int?
    @State private var calendarName: String?

    private var grid: [Date] { CalendarDates.monthGrid(month) }
    private var zone: TimeZone { result.flatMap { TimeZone(identifier: $0.timezone) } ?? .current }
    private var today: String { CalendarDates.key(.now, in: zone) }

    private var dates: [Date] {
        if mode == .month { return grid }
        return (0..<(mode == .three ? 3 : 7)).map { CalendarDates.add($0, .day, to: focus) }
    }
    private var days: [FamilyWeek.Day] {
        (result?.days ?? []).map { $0.filtered(member: member, calendar: calendarName) }
    }
    private func move(_ direction: Int) {
        followsToday = false
        focus = mode == .month ? CalendarDates.add(direction, .month, to: focus) : CalendarDates.add(direction * dates.count, .day, to: focus)
    }

    var body: some View {
        Group {
            // Only the very first load shows a spinner; after that the last
            // calendar stays up while a fresh one loads.
            if result == nil && loading {
                Color.clear
            } else if let problem {
                CalendarLoadError(message: problem) { Task { await load() } }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if mode == .agenda {
                List {
                    ForEach(days) { day in
                        Section(CalendarDates.date(day.date).map { CalendarDates.label($0, .dateTime.weekday(.wide).month().day()) } ?? day.weekday) {
                            DayAgenda(day: day, family: FamilyClient(session: session, household: household))
                        }
                    }
                }.refreshable { await load() }
            } else if mode == .three {
                ThreeDayCalendar(days: days, zone: zone, family: FamilyClient(session: session, household: household))
            } else {
                ScrollView {
                    VStack(spacing: 1) {
                        weekdayHeader
                        let byDate = Dictionary(uniqueKeysWithValues: (result?.days ?? []).map { ($0.date, $0.filtered(member: member, calendar: calendarName)) })
                        ForEach(Array(stride(from: 0, to: grid.count, by: 7)), id: \.self) { index in
                            let dates = Array(grid[index..<(index + 7)])
                            MonthWeekRow(dates: dates, byDate: byDate, month: month, today: today) { date in
                                if CalendarDates.monthStart(date) == month { focus = date; followsToday = false }
                                selectedDay = byDate[CalendarDates.key(date)]
                            }
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.bottom, 12)
                    .frame(maxWidth: 720)
                    .frame(maxWidth: .infinity)
                }
                .refreshable { await load() }
            }
        }
        .navigationTitle("Calendar")
        .navigationBarTitleDisplayMode(.inline)
        .background(Color(uiColor: .systemGroupedBackground))
        .safeAreaInset(edge: .top, spacing: 0) {
            VStack(spacing: 0) {
                Picker("Calendar view", selection: $mode) {
                    ForEach(Mode.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }.pickerStyle(.segmented).padding(.horizontal).padding(.vertical, 4)
                DateNavigation(
                    title: mode == .month ? CalendarDates.label(month, .dateTime.month(.wide).year()) : CalendarDates.label(focus, .dateTime.month(.wide).day()),
                    previousLabel: "Previous \(mode.rawValue) period", nextLabel: "Next \(mode.rawValue) period",
                    previous: { move(-1) },
                    today: { if let date = CalendarDates.date(today) { focus = date; followsToday = true } },
                    next: { move(1) }
                )
                MemberFilter(family: FamilyClient(session: session, household: household), member: $member)
            }
        }
        .fullScreenLoading(result == nil && loading)
        .onChange(of: session.calendarRevision) { Task { await load() } }
        .environment(\.timeZone, zone)
        .task(id: dates) { await load() }
        .toolbar {
            ToolbarItemGroup(placement: .topBarLeading) {
                Menu {
                    Picker("Calendar", selection: $calendarName) {
                        Text("All calendars").tag(nil as String?)
                        let names = Set((result?.days ?? []).flatMap { $0.events.compactMap(\.calendar) } + [calendarName].compactMap { $0 })
                        ForEach(names.sorted(), id: \.self) { Text($0).tag(Optional($0)) }
                    }
                } label: { Label("Filter by calendar", systemImage: calendarName == nil ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill") }
                Button("Add event", systemImage: "plus") { adding = true }
            }
        }
        .sheet(isPresented: $adding) {
            AddEventView(family: FamilyClient(session: session, household: household), timezone: zone) {
                adding = false
                session.calendarRevision += 1
            }
        }
        .sheet(item: $selectedDay) { day in
            // Reads the day from the latest load, so an event deleted or edited
            // from this sheet doesn't linger in it.
            let current = result?.days.first(where: { $0.date == day.date })?.filtered(member: member, calendar: calendarName) ?? day
            NavigationStack {
                List { DayAgenda(day: current, family: FamilyClient(session: session, household: household)) }
                    .environment(\.timeZone, zone)
                    .navigationTitle(CalendarDates.date(day.date).map {
                        CalendarDates.label($0, .dateTime.weekday(.abbreviated).month(.abbreviated).day())
                    } ?? day.weekday)
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") { selectedDay = nil }
                        }
                    }
            }
        }
    }

    private var weekdayHeader: some View {
        HStack(spacing: 1) {
            ForEach(Array(CalendarDates.calendar.shortStandaloneWeekdaySymbols.enumerated()), id: \.offset) { _, day in
                Text(day)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
            }
        }
        .padding(.vertical, 9)
        .accessibilityHidden(true)
    }

    private func load() async {
        let requested = dates
        loading = true
        problem = nil
        defer { if requested == dates && !Task.isCancelled { loading = false } }
        do {
            let loaded = try await session.loadWeek(household: household, start: requested.first.map { CalendarDates.key($0) }, days: requested.count)
            guard requested == dates && !Task.isCancelled else { return }
            result = loaded
            if let date = selectedDay?.date {
                selectedDay = loaded.days.first { $0.date == date }?.filtered(member: member, calendar: calendarName)
            }
            // Land on the family's today the first time, and again whenever the
            // date has rolled over while the app stayed open.
            if !hasLoaded || followsToday {
                hasLoaded = true
                if let familyDate = CalendarDates.date(today), familyDate != focus {
                    focus = familyDate
                }
            }
        } catch {
            guard requested == dates && !Task.isCancelled else { return }
            problem = error.localizedDescription
        }
    }
}

struct MonthWeekRow: View {
    let dates: [Date]
    let byDate: [String: FamilyWeek.Day]
    let month: Date
    let today: String
    let select: (Date) -> Void
    @ScaledMetric(relativeTo: .caption2) private var barHeight = 17.0
    private let visibleLanes = 4
    private let dayHeader = 26.0

    var body: some View {
        let dateKeys = dates.map { CalendarDates.key($0) }
        let days = dateKeys.map { byDate[$0] }
        let layout = MonthWeekLayout(days: days.map { $0?.events ?? [] }, visibleLanes: visibleLanes)
        let spacing = 2.0
        let rowHeight = dayHeader + Double(visibleLanes) * (barHeight + spacing) + barHeight + 4

        GeometryReader { proxy in
            let column = proxy.size.width / 7
            HStack(spacing: 0) {
                ForEach(dates.indices, id: \.self) { index in
                    let date = dates[index]
                    let day = days[index]
                    let current = dateKeys[index] == today
                    let inMonth = CalendarDates.calendar.isDate(date, equalTo: month, toGranularity: .month)
                    Button { select(date) } label: {
                        VStack(spacing: 0) {
                            Text(String(CalendarDates.calendar.component(.day, from: date)))
                                .font(.caption.weight(current ? .bold : .medium))
                                .monospacedDigit()
                                .foregroundStyle(current ? Color.parsonageGreen : (inMonth ? Color.primary : Color.secondary))
                                .frame(maxWidth: .infinity)
                                .frame(height: dayHeader)
                            Spacer(minLength: 0)
                            if layout.hidden[index] > 0 {
                                Text("+\(layout.hidden[index]) more")
                                    .font(.system(size: 9, weight: .semibold))
                                    .lineLimit(1).minimumScaleFactor(0.7)
                                    .foregroundStyle(.secondary)
                                    .frame(height: barHeight)
                            } else {
                                Spacer().frame(height: barHeight)
                            }
                        }
                        .padding(.bottom, 3)
                        .frame(width: column, height: rowHeight)
                        .background(current ? Color.parsonageGreen.opacity(0.09) : Color(uiColor: inMonth ? .secondarySystemGroupedBackground : .systemGroupedBackground))
                        .overlay(alignment: .trailing) { Rectangle().fill(Color(uiColor: .separator).opacity(0.35)).frame(width: 0.5) }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(CalendarDates.label(date, .dateTime.weekday(.wide).month(.wide).day()))
                    .accessibilityValue(day?.events.map(\.spokenLabel).joined(separator: ", ") ?? "")
                    .accessibilityHint("Shows the full day")
                }
            }
            ForEach(layout.bars) { bar in
                MonthEventBar(event: bar.event)
                    .frame(width: column * Double(bar.last - bar.first + 1) - 3, height: barHeight)
                    .offset(x: column * Double(bar.first) + 1.5,
                            y: dayHeader + Double(bar.lane) * (barHeight + spacing))
            }
        }
        .frame(height: rowHeight)
    }
}

private struct MonthEventBar: View {
    let event: FamilyWeek.Event

    var body: some View {
        let colors = event.displayColors
        HStack(spacing: 3) {
            HStack(spacing: 1) {
                ForEach(Array(colors.prefix(3).enumerated()), id: \.offset) { _, color in
                    Rectangle().fill(color).frame(width: 2)
                }
            }
            Text(event.label)
                .font(.system(.caption2, design: .default, weight: .semibold))
                .foregroundStyle(.primary)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.trailing, 2)
        }
        .background(colors[0].opacity(0.25))
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .clipped()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct MonthWeekLayout {
    struct Bar: Identifiable {
        var id: String { event.id }
        let event: FamilyWeek.Event
        let first: Int
        let last: Int
        let lane: Int
    }

    let bars: [Bar]
    let hidden: [Int]

    init(days: [[FamilyWeek.Event]], visibleLanes: Int) {
        var spans: [String: (event: FamilyWeek.Event, first: Int, last: Int)] = [:]
        for (index, events) in days.enumerated() {
            for event in events {
                if let previous = spans[event.id] {
                    spans[event.id] = (event, previous.first, index)
                } else {
                    spans[event.id] = (event, index, index)
                }
            }
        }

        let sorted = spans.values.sorted { left, right in
            if left.first != right.first { return left.first < right.first }
            if left.last != right.last { return left.last > right.last }
            if left.event.allDay != right.event.allDay { return left.event.allDay }
            let a = left.event.startsAt ?? .distantPast
            let b = right.event.startsAt ?? .distantPast
            if a != b { return a < b }
            return left.event.id < right.event.id
        }
        var ends = Array(repeating: -1, count: min(visibleLanes, sorted.count))
        var bars: [Bar] = []
        var hidden = Array(repeating: 0, count: days.count)
        for span in sorted {
            if let lane = ends.firstIndex(where: { $0 < span.first }) {
                ends[lane] = span.last
                bars.append(Bar(event: span.event, first: span.first, last: span.last, lane: lane))
            } else {
                for day in span.first...span.last { hidden[day] += 1 }
            }
        }
        self.bars = bars
        self.hidden = hidden
    }
}
