import SwiftUI

struct WeekScreen: View {
    let session: AppSession
    let household: Household
    /// Goes up each time the Today widget is tapped.
    var todayRequest = 0
    @State private var selectedStart: String?
    @State private var member: Int?
    @State private var week: FamilyWeek?
    @State private var problem: String?
    @State private var loading = true

    var body: some View {
        Group {
            // Once a week has loaded it stays on screen while the next load
            // runs (coming back to the tab, pull to refresh, a new week), so
            // switching tabs never blanks the screen.
            if let week {
                List {
                    if let problem {
                        Label(problem, systemImage: "exclamationmark.circle")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(week.days) { day in
                        Section {
                            DayAgenda(day: day.filtered(member: member), family: FamilyClient(session: session, household: household))
                        } header: {
                            Text(dayHeader(day))
                        }
                    }
                }
                .listStyle(.insetGrouped)
                .environment(\.timeZone, TimeZone(identifier: week.timezone) ?? .current)
                .refreshable { await load() }
            } else if loading {
                Color.clear
            } else {
                CalendarLoadError(message: problem) { Task { await load() } }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .navigationTitle("This Week")
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .top, spacing: 0) {
            VStack(spacing: 0) {
                DateNavigation(
                    title: week.map { rangeTitle($0) } ?? household.name,
                    previousLabel: "Previous week", nextLabel: "Next week",
                    previous: { move(-7) }, today: { selectedStart = nil },
                    next: { move(7) }
                )
                .disabled(week == nil)
                MemberFilter(family: FamilyClient(session: session, household: household), member: $member)
            }
        }
        .fullScreenLoading(week == nil && loading)
        .onChange(of: session.calendarRevision) { Task { await load() } }
        .onChange(of: todayRequest) {
            if selectedStart == nil { Task { await load() } } else { selectedStart = nil }
        }
        .task(id: selectedStart) { await load() }
    }

    private func move(_ days: Int) {
        guard let start = week.flatMap({ CalendarDates.date($0.start) }) else { return }
        selectedStart = CalendarDates.key(CalendarDates.add(days, .day, to: start))
    }

    private func load() async {
        let requested = selectedStart
        loading = true
        problem = nil
        defer { if requested == selectedStart && !Task.isCancelled { loading = false } }
        do {
            let loaded = try await session.loadWeek(household: household, start: requested)
            guard requested == selectedStart && !Task.isCancelled else { return }
            week = loaded
        } catch {
            guard requested == selectedStart && !Task.isCancelled else { return }
            problem = error.localizedDescription
        }
    }

    private func dayHeader(_ day: FamilyWeek.Day) -> String {
        guard let date = CalendarDates.date(day.date) else { return day.weekday }
        return CalendarDates.label(date, .dateTime.weekday(.wide).month(.abbreviated).day())
    }

    private func rangeTitle(_ week: FamilyWeek) -> String {
        guard let start = CalendarDates.date(week.start), let end = CalendarDates.date(week.end) else { return household.name }
        return "\(CalendarDates.label(start, .dateTime.month(.abbreviated).day())) – \(CalendarDates.label(end, .dateTime.month(.abbreviated).day()))"
    }
}

struct DateNavigation: View {
    let title: String
    let previousLabel: String
    let nextLabel: String
    let previous: () -> Void
    let today: () -> Void
    let next: () -> Void

    var body: some View {
        HStack(spacing: 4) {
            Text(title)
                .font(.system(.title3, design: .serif, weight: .semibold))
                .accessibilityAddTraits(.isHeader)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 4)
            Button(action: previous) { Image(systemName: "chevron.left").frame(width: 38, height: 44) }
                .accessibilityLabel(previousLabel)
            Button("Today", action: today)
                .font(.subheadline.weight(.medium))
                .frame(minHeight: 44)
            Button(action: next) { Image(systemName: "chevron.right").frame(width: 38, height: 44) }
                .accessibilityLabel(nextLabel)
        }
        .buttonStyle(.plain)
        .foregroundStyle(Color.parsonageGreen)
        .padding(.horizontal, 14)
        .padding(.vertical, 4)
        .background(Color(uiColor: .systemBackground))
    }
}

/// The whole screen while a tab loads for the first time: the Parsonage mark
/// and a spinner on a plain background, with the navigation bar, date
/// header and filters hidden so nothing sits half-drawn around it. The tab
/// bar stays, so you can still switch tabs.
struct FullScreenLoader: View {
    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: "house.lodge")
                .font(.system(size: 30, weight: .semibold))
                .foregroundStyle(Color.parsonageGreen)
                .frame(width: 68, height: 68)
                .background(Color.parsonageGreen.opacity(0.13), in: RoundedRectangle(cornerRadius: 20))
            ProgressView()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(uiColor: .systemGroupedBackground))
        .ignoresSafeArea()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Loading")
    }
}

extension View {
    /// Covers the screen with ``FullScreenLoader`` and hides the navigation
    /// bar while `loading` is true.
    func fullScreenLoading(_ loading: Bool) -> some View {
        self
            .overlay { if loading { FullScreenLoader().transition(.opacity) } }
            .toolbar(loading ? .hidden : .automatic, for: .navigationBar)
            .animation(.easeOut(duration: 0.2), value: loading)
    }
}

struct CalendarLoadError: View {
    let message: String?
    let retry: () -> Void

    var body: some View {
        ContentUnavailableView {
            Label("Calendar unavailable", systemImage: "calendar.badge.exclamationmark")
        } description: {
            Text(message ?? "Try loading it again.")
        } actions: {
            Button("Try again", action: retry)
                .buttonStyle(.bordered)
        }
    }
}

struct DayAgenda: View {
    let day: FamilyWeek.Day
    let family: FamilyClient

    var body: some View {
        if day.events.isEmpty && day.meals.isEmpty {
            Text("Nothing planned").foregroundStyle(.secondary)
        }
        ForEach(day.events) { event in
            if let id = event.eventId {
                NavigationLink {
                    EventDetails(family: family, event: event, id: id)
                } label: { EventAgendaRow(event: event) }
            } else { EventAgendaRow(event: event) }
        }
        ForEach(FamilyWeek.Meal.Slot.allCases, id: \.self) { slot in
            if let meal = day.meals.first(where: { $0.meal == slot }) {
                Label {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(meal.title).foregroundStyle(.primary)
                        Text(slot.rawValue.capitalized + (meal.kind == "out" && meal.title != "Eating out" ? " · Eating out" : ""))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                } icon: {
                    Image(systemName: slot.symbol).foregroundStyle(Color.parsonageGreen)
                }
            }
        }
    }
}

struct EventAgendaRow: View {
    let event: FamilyWeek.Event
    @Environment(\.timeZone) private var zone

    var body: some View {
        HStack(alignment: .top, spacing: 11) {
            RoundedRectangle(cornerRadius: 1.5)
                .fill(event.displayColors[0])
                .frame(width: 4, height: 32)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(event.label).font(.subheadline.weight(.semibold))
                    .accessibilityLabel(event.spokenLabel)
                Text([timeLabel, event.calendar, event.location].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary)
                if let notes = event.notes, !notes.isEmpty {
                    Text(notes).font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .accessibilityElement(children: .combine)
        .help(event.spokenLabel)
    }

    private var timeLabel: String? {
        if event.allDay { return "All day" }
        guard let start = event.startsAt else { return nil }
        let style = timeStyle
        if let end = event.endsAt { return "\(start.formatted(style)) – \(end.formatted(style))" }
        return start.formatted(style)
    }

    private var timeStyle: Date.FormatStyle {
        var style = Date.FormatStyle.dateTime.hour().minute()
        style.timeZone = zone
        return style
    }
}

extension FamilyWeek.Event {
    var displayColors: [Color] {
        let memberColors = colors.compactMap(Color.init(eventHex:))
        if !memberColors.isEmpty { return memberColors }
        guard let calendar, !calendar.isEmpty else { return [.parsonageGreen] }

        let palette: [Color] = [.teal, .purple, .orange, .indigo, .pink, .blue]
        let index = calendar.unicodeScalars.reduce(0) { ($0 * 31 + Int($1.value)) % palette.count }
        return [palette[index]]
    }
}
