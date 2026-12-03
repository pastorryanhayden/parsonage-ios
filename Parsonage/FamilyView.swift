import SwiftUI

struct FamilyView: View {
    let family: FamilyClient
    var body: some View {
        Loaded(load: { () -> Details in try await family.get("household") }) { details in
            List {
                Section(family.household.name) {
                    ForEach(details.members) { member in
                        HStack {
                            Circle().fill(Color(eventHex: member.color ?? "") ?? .parsonageGreen).frame(width: 14, height: 14)
                            LabeledContent(member.name, value: member.role.capitalized)
                        }
                    }
                    LabeledContent("Time zone", value: details.timezone)
                }
                Section("Shopping") {
                    ForEach(details.stores) { Label($0.name, systemImage: "storefront") }
                }
                Section {
                    NavigationLink("My reminder settings") {
                        Loaded(load: { () -> ReminderOptions in try await family.get("reminder-settings") }) {
                            ReminderForm(family: family, options: $0)
                        }.navigationTitle("My reminders")
                    }
                    NavigationLink("Calendar imports and sharing") { CalendarSettings(family: family) }
                    WebSettingsLink(title: "Manage family and assistants", path: "family")
                    WebSettingsLink(title: "Account and security", path: "account")
                }
            }
        }.navigationTitle("Family")
    }

    private struct Details: Decodable {
        let timezone: String
        let stores: [NamedRow]
        let members: [Member]
        struct Member: Decodable, Identifiable {
            let id: Int
            let name: String
            let role: String
            let color: String?
        }
    }
}

private struct ReminderOptions: Decodable {
    var sms: Bool
    var email: Bool
    var phone: String?
    var minutes: Int
    let smsAvailable: Bool
    let emailAvailable: Bool
}

private struct ReminderForm: View {
    let family: FamilyClient
    @State var options: ReminderOptions
    @Environment(\.dismiss) var dismiss
    var body: some View {
        Form {
            Section {
                Toggle("Text message", isOn: $options.sms).disabled(!options.smsAvailable && !options.sms)
                if options.sms {
                    TextField("Phone with country code", text: Binding(get: { options.phone ?? "" }, set: { options.phone = $0 })).keyboardType(.phonePad)
                }
                Toggle("Email", isOn: $options.email).disabled(!options.emailAvailable && !options.email)
                Picker("Default notice", selection: $options.minutes) {
                    ForEach([5, 15, 30, 60, 120, 1440], id: \.self) { minutes in
                        Text(minutes == 1440 ? "1 day" : "\(minutes) minutes").tag(minutes)
                    }
                }
            } footer: { Text("Choose reminders on each event you want to hear about.") }
            SaveButton(title: "Save changes") {
                try await family.save("reminder-settings", "PUT", ["sms": options.sms ? "1" : "0", "email": options.email ? "1" : "0",
                    "minutes": String(options.minutes), "phone": options.phone ?? ""])
                dismiss()
            }
        }
    }
}
