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
                } else { LabeledContent("Applies to", value: "Everyone") }
            }
            Loaded(load: { () -> EventNotice in try await family.get("events/\(id)/my-reminder") }) { notice in
                EventNoticeForm(family: family, id: id, notice: notice)
            }
            Loaded(load: { () -> EditableEvent in try await family.get("events/\(id)") }) { original in
                if !original.readOnly {
                    Button(original.rrule == nil ? "Edit event" : "Edit repeating series") { editing = true }
                        .sheet(isPresented: $editing) {
                            AddEventView(family: family, timezone: timezone, event: original) {
                                editing = false
                                family.session.calendarRevision += 1
                                dismiss()
                            }
                        }
                }
            }
        }.navigationTitle("Event")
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
