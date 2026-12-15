import SwiftUI

struct EventDetails: View {
    let family: FamilyClient
    let event: FamilyWeek.Event
    let id: Int
    @Environment(\.timeZone) var timezone
    @Environment(\.dismiss) var dismiss
    @State private var editing = false
    var body: some View {
        List {
            Section {
                EventAgendaRow(event: event)
                LabeledContent("Calendar", value: event.calendar ?? "Family calendar")
                if let ids = event.memberIds, !ids.isEmpty {
                    Loaded(load: { () -> [MemberFilter.Person] in try await family.get("members") }) { members in
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Family members").font(.caption).foregroundStyle(.secondary)
                            ForEach(members.filter { ids.contains($0.id) }) { member in
                                HStack {
                                    Circle().fill(Color(eventHex: member.color ?? "") ?? .parsonageGreen)
                                        .frame(width: 12, height: 12)
                                    Text(member.name)
                                }
                            }
                        }
                    }
                } else if let who = event.who, !who.isEmpty {
                    LabeledContent("For", value: who)
                } else { LabeledContent("Applies to", value: "Everyone") }
            }
            Loaded(load: { () -> EventNotice in try await family.get("events/\(id)/my-reminder") }) { notice in
                EventNoticeForm(family: family, id: id, notice: notice)
            }
            Loaded(load: { () -> EditableEvent in try await family.get("events/\(id)") }) { original in
                if original.readOnly {
                    Text("From \(event.calendar ?? "another calendar"), so change or delete it there.")
                        .font(.footnote).foregroundStyle(.secondary)
                } else {
                    Button(original.rrule == nil ? "Edit event" : "Edit repeating series") { editing = true }
                        .sheet(isPresented: $editing) {
                            AddEventView(family: family, timezone: timezone, event: original) {
                                editing = false
                                family.session.calendarRevision += 1
                                dismiss()
                            }
                        }
                    DeleteEventSection(family: family, id: id, title: original.title, date: event.occurrenceDate, repeats: original.rrule != nil) {
                        family.session.calendarRevision += 1
                        dismiss()
                    }
                }
            }
        }.navigationTitle("Event")
    }
}

/// Deletes the event after asking. A repeating one can lose just this day,
/// this day and the later ones, or every one.
private struct DeleteEventSection: View {
    let family: FamilyClient
    let id: Int
    let title: String
    /// The day this occurrence starts on (YYYY-MM-DD).
    let date: String?
    let repeats: Bool
    let deleted: () -> Void
    @State private var asking = false
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        Section {
            Button(role: .destructive) { asking = true } label: {
                HStack {
                    Label(repeats ? "Delete…" : "Delete event", systemImage: "trash")
                    if busy { Spacer(); ProgressView() }
                }
            }
            .disabled(busy)
            .confirmationDialog("Delete “\(title)”?", isPresented: $asking, titleVisibility: .visible) {
                if repeats {
                    if let date {
                        Button("Just \(dayLabel(date))", role: .destructive) { remove(date: date, following: false) }
                        Button("This and later ones", role: .destructive) { remove(date: date, following: true) }
                    }
                    Button("Every one", role: .destructive) { remove(date: nil, following: false) }
                } else {
                    Button("Delete event", role: .destructive) { remove(date: nil, following: false) }
                }
                Button("Keep it", role: .cancel) {}
            } message: {
                Text(repeats ? "This event repeats. It comes off everyone’s calendar." : "It comes off everyone’s calendar.")
            }
        }
        .alert("Couldn’t delete the event", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK") {}
        } message: { Text(error ?? "") }
    }

    private func dayLabel(_ key: String) -> String {
        CalendarDates.date(key).map { CalendarDates.label($0, .dateTime.weekday(.abbreviated).month(.abbreviated).day()) } ?? key
    }

    private func remove(date: String?, following: Bool) {
        guard !busy else { return }
        busy = true
        var query: [URLQueryItem] = []
        if let date { query.append(URLQueryItem(name: "date", value: date)) }
        if following { query.append(URLQueryItem(name: "following", value: "1")) }
        Task {
            defer { busy = false }
            do {
                let _: ParsonageAPI.EmptyResponse = try await family.session.resource("events/\(id)", household: family.household, method: "DELETE", query: query)
                deleted()
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}

private struct EventNotice: Decodable {
    let canSet: Bool
    let smsEnabled: Bool
    let emailEnabled: Bool
    var sms: Bool
    var email: Bool
    var minutes: Int?
}

private struct EventNoticeForm: View {
    let family: FamilyClient
    let id: Int
    @State var notice: EventNotice
    @Environment(\.dismiss) var dismiss
    var body: some View {
        Section {
            Toggle("Text message", isOn: $notice.sms).disabled(!notice.sms && !(notice.canSet && notice.smsEnabled))
            Toggle("Email", isOn: $notice.email).disabled(!notice.email && !(notice.canSet && notice.emailEnabled))
            Picker("Notice", selection: $notice.minutes) {
                Text("My default").tag(nil as Int?)
                ForEach([5, 15, 30, 60, 120, 1440], id: \.self) { minutes in
                    Text(minutes == 1440 ? "1 day" : "\(minutes) minutes").tag(Optional(minutes))
                }
            }
            SaveButton(title: "Save reminder") {
                var fields = ["sms": notice.sms ? "1" : "0", "email": notice.email ? "1" : "0"]
                fields["minutes"] = notice.minutes.map(String.init)
                try await family.save("events/\(id)/my-reminder", "PUT", fields)
                dismiss()
            }
        } header: { Text("My reminder") } footer: {
            Text("Allow text or email in Family settings first. For recurring events, this applies to the series.")
        }
    }
}
