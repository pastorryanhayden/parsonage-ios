import SwiftUI

struct EditableEvent: Decodable {
    let id: Int
    let title: String
    let location: String?
    let notes: String?
    let allDay: Bool
    let startDate: String?
    let endDate: String?
    let startsAt: Date?
    let endsAt: Date?
    let namedCalendarId: Int?
    let memberIds: [Int]
    let rrule: String?
    let readOnly: Bool
}

struct AddEventView: View {
    let family: FamilyClient
    let timezone: TimeZone
    let saved: () -> Void
    @Environment(\.dismiss) var dismiss
    @State private var title = ""
    @State private var location = ""
    @State private var notes = ""
    @State private var allDay = false
    @State private var start = Date()
    @State private var end = Date().addingTimeInterval(3600)
    @State private var calendar: Int?
    @State private var attendees = Set<Int>()

    let event: EditableEvent?

    init(family: FamilyClient, timezone: TimeZone, event: EditableEvent? = nil, saved: @escaping () -> Void) {
        self.family = family
        self.timezone = timezone
        self.event = event
        self.saved = saved
        let format = DateFormatter()
        format.calendar = CalendarDates.calendar
        format.locale = Locale(identifier: "en_US_POSIX")
        format.timeZone = timezone
        format.dateFormat = "yyyy-MM-dd"
        let first = event?.startsAt ?? event?.startDate.flatMap(format.date(from:)) ?? Date()
        _start = State(initialValue: first)
        _end = State(initialValue: event?.endsAt ?? event?.endDate.flatMap(format.date(from:)) ?? (event == nil ? first.addingTimeInterval(3600) : first))
        _title = State(initialValue: event?.title ?? "")
        _location = State(initialValue: event?.location ?? "")
        _notes = State(initialValue: event?.notes ?? "")
        _calendar = State(initialValue: event?.namedCalendarId)
        _attendees = State(initialValue: Set(event?.memberIds ?? []))
        _allDay = State(initialValue: event?.allDay ?? false)
    }

    var body: some View {
        NavigationStack {
            Form {
                TextField("Event title", text: $title)
                TextField("Location", text: $location)
                Toggle("All day", isOn: $allDay)
                DatePicker("Starts", selection: $start, displayedComponents: allDay ? [.date] : [.date, .hourAndMinute])
                DatePicker("Ends", selection: $end, in: start..., displayedComponents: allDay ? [.date] : [.date, .hourAndMinute])
                Loaded(load: { () -> [NamedRow] in try await family.get("named-calendars") }) { calendars in
                    Picker("Calendar", selection: $calendar) {
                        Text("Family").tag(nil as Int?)
                        ForEach(calendars) { Text($0.name).tag(Optional($0.id)) }
                    }
                }
                Section("Family members") {
                    Loaded(load: { () -> [NamedRow] in try await family.get("members") }) { members in
                        ForEach(members) { member in
                            Toggle(member.name, isOn: Binding(get: { attendees.contains(member.id) }, set: {
                                if $0 { attendees.insert(member.id) } else { attendees.remove(member.id) }
                            }))
                        }
                    }
                }
                TextField("Notes", text: $notes, axis: .vertical)
                SaveButton(title: event == nil ? "Add event" : "Save event") {
                    var fields: [String: Any] = ["member_ids": attendees.sorted(), "title": title, "location": location, "notes": notes, "all_day": allDay ? "1" : "0"]
                    if allDay {
                        fields["start_date"] = CalendarDates.key(start, in: timezone)
                        fields["end_date"] = CalendarDates.key(end, in: timezone)
                    } else {
                        fields["starts_at"] = start.ISO8601Format()
                        fields["ends_at"] = end.ISO8601Format()
                    }
                    fields["named_calendar_id"] = calendar.map { $0 as Any } ?? NSNull()
                    let body = try JSONSerialization.data(withJSONObject: fields)
                    let _: ParsonageAPI.EmptyResponse = try await family.session.resource(event.map { "events/\($0.id)" } ?? "events", household: family.household, method: event == nil ? "POST" : "PATCH", body: body)
                    saved()
                }.disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .onChange(of: start) { previous, date in
                if end < date { end = date.addingTimeInterval(max(0, end.timeIntervalSince(previous))) }
            }
            .environment(\.timeZone, timezone)
            .navigationTitle(event == nil ? "New event" : event?.rrule == nil ? "Edit event" : "Edit series")
            .toolbar { Button("Cancel") { dismiss() } }
        }
    }
}
