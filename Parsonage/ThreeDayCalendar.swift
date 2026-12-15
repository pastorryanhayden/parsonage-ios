import SwiftUI

struct ThreeDayCalendar: View {
    let days: [FamilyWeek.Day]
    let zone: TimeZone
    let family: FamilyClient
    private let gutter: CGFloat = 42
    private let hour: CGFloat = 58

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                Color.clear.frame(width: gutter, height: 1)
                ForEach(days) { day in
                    Text(CalendarDates.date(day.date).map { CalendarDates.label($0, .dateTime.weekday(.abbreviated).day()) } ?? day.weekday)
                        .font(.subheadline.bold()).frame(maxWidth: .infinity)
                }
            }.padding(.vertical, 6)
            let allDay = MonthWeekLayout(days: days.map { $0.events.filter(\.allDay) }, visibleLanes: Int.max)
            if !allDay.bars.isEmpty {
                HStack(alignment: .top, spacing: 0) {
                    Text("All day").font(.caption2).frame(width: gutter)
                    GeometryReader { geometry in
                        let column = geometry.size.width / 3
                        ForEach(allDay.bars) { bar in
                            eventLink(bar.event)
                                .frame(width: max(1, CGFloat(bar.last - bar.first + 1) * column - 2), height: 23)
                                .offset(x: CGFloat(bar.first) * column, y: CGFloat(bar.lane) * 25)
                        }
                    }.frame(height: CGFloat((allDay.bars.map(\.lane).max() ?? 0) + 1) * 25)
                }
            }
            ScrollViewReader { scroll in
                ScrollView {
                    ZStack(alignment: .topLeading) {
                        VStack(spacing: 0) {
                            ForEach(0..<24, id: \.self) { h in
                                HStack(alignment: .top, spacing: 0) {
                                    Text("\(h % 12 == 0 ? 12 : h % 12)\(h < 12 ? "a" : "p")")
                                        .font(.caption2).frame(width: gutter)
                                    Rectangle().fill(.quaternary).frame(height: 1)
                                }.frame(height: hour, alignment: .top).id(h)
                            }
                        }
                        HStack(alignment: .top, spacing: 0) {
                            Color.clear.frame(width: gutter)
                            ForEach(days) { day in
                                GeometryReader { geometry in
                                    let width = geometry.size.width
                                    Rectangle().fill(.quaternary).frame(width: 1)
                                    ForEach(TimedPlacement.layout(day: day, zone: zone)) { slot in
                                        let column = width / CGFloat(slot.count)
                                        eventLink(slot.event)
                                            .frame(width: max(1, column - 2), height: max(1, (slot.end - slot.start) * hour / 60 - 1))
                                            .offset(x: CGFloat(slot.lane) * column + 1, y: slot.start * hour / 60)
                                    }
                                }
                            }
                        }.frame(height: hour * 24)
                    }
                }
                .onAppear {
                    let earliest = days.flatMap { TimedPlacement.layout(day: $0, zone: zone) }.map(\.start).min()
                    scroll.scrollTo(max(0, Int((earliest ?? 480) / 60) - 1), anchor: .top)
                }
            }
        }
    }

    private func eventLink(_ event: FamilyWeek.Event) -> some View {
        NavigationLink {
            if let id = event.eventId { EventDetails(family: family, event: event, id: id) }
        } label: {
            Text(event.label).font(.caption.weight(.semibold))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .padding(.horizontal, 3)
                .background(event.displayColors[0].opacity(0.24))
                .overlay(alignment: .leading) { Rectangle().fill(event.displayColors[0]).frame(width: 2) }
                .clipShape(RoundedRectangle(cornerRadius: 3))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(event.spokenLabel)
        .help(event.spokenLabel)
    }
}

struct TimedPlacement: Identifiable {
    let event: FamilyWeek.Event
    let start: CGFloat
    let end: CGFloat
    var lane = 0
    var count = 1
    var id: String { event.id }

    static func layout(day: FamilyWeek.Day, zone: TimeZone) -> [Self] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        func minute(_ date: Date) -> CGFloat {
            let key = CalendarDates.key(date, in: zone)
            if key < day.date { return 0 }
            if key > day.date { return 1440 }
            return CGFloat(calendar.component(.hour, from: date) * 60 + calendar.component(.minute, from: date))
        }
        let slots = day.events.compactMap { event -> Self? in
            guard !event.allDay, let date = event.startsAt else { return nil }
            let start = minute(date)
            let end = min(1440, max(start + 20, event.endsAt.map(minute) ?? start + 30))
            return Self(event: event, start: start, end: end)
        }.sorted { ($0.start, $0.event.id) < ($1.start, $1.event.id) }

        var output: [Self] = []
        var laneEnds: [CGFloat] = []
        var groupStart = 0
        for var slot in slots {
            if laneEnds.allSatisfy({ $0 <= slot.start }) {
                for index in groupStart..<output.count { output[index].count = laneEnds.count }
                groupStart = output.count
                laneEnds = []
            }
            slot.lane = laneEnds.firstIndex(where: { $0 <= slot.start }) ?? laneEnds.count
            if slot.lane == laneEnds.count { laneEnds.append(slot.end) } else { laneEnds[slot.lane] = slot.end }
            output.append(slot)
        }
        for index in groupStart..<output.count { output[index].count = laneEnds.count }
        return output
    }
}
