import SwiftUI

struct FamilyView: View {
    let family: FamilyClient
    /// Colors picked here since the last load, so a row shows its new color
    /// right away, before the list is loaded again.
    @State private var picked: [Int: String] = [:]
    @State private var choosingColor: Details.Member?

    var body: some View {
        Loaded(load: { () -> Details in try await family.get("household") }) { details in
            List {
                Section {
                    ForEach(details.members) { member in
                        Button { choosingColor = member } label: {
                            HStack {
                                Circle().fill(Color(eventHex: picked[member.id] ?? member.color ?? "") ?? .parsonageGreen).frame(width: 14, height: 14)
                                LabeledContent(member.name, value: member.role.capitalized)
                            }
                        }
                        .foregroundStyle(.primary)
                        .accessibilityHint("Choose \(member.name)’s color")
                    }
                    LabeledContent("Time zone", value: details.timezone)
                } header: { Text(family.household.name) } footer: { Text("Tap a person to choose their color on the calendar.") }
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
        }
        .navigationTitle("Family")
        .sheet(item: $choosingColor) { member in
            PersonColorPicker(family: family, name: member.name, memberID: member.id,
                              current: picked[member.id] ?? member.color) { picked[member.id] = $0 }
        }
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

/// The family's person colors. Keep in step with Membership::COLORS in the
/// API and COLOR_CHOICES in its web app; new colors go at the end.
struct PersonColor: Identifiable {
    let hex: String
    let name: String
    var id: String { hex }

    static let all: [PersonColor] = [
        .init(hex: "#2F6FDE", name: "Blue"), .init(hex: "#D6336C", name: "Pink"),
        .init(hex: "#2B9348", name: "Green"), .init(hex: "#F08C00", name: "Amber"),
        .init(hex: "#7048E8", name: "Violet"), .init(hex: "#0C8599", name: "Teal"),
        .init(hex: "#C2255C", name: "Raspberry"), .init(hex: "#5C940D", name: "Olive"),
        .init(hex: "#E03131", name: "Red"), .init(hex: "#2B9BD8", name: "Sky"),
        .init(hex: "#AE3EC9", name: "Purple"), .init(hex: "#0CA678", name: "Mint"),
        .init(hex: "#E8590C", name: "Orange"), .init(hex: "#9C6B3C", name: "Brown"),
        .init(hex: "#E8749C", name: "Rose"), .init(hex: "#C99400", name: "Gold"),
        .init(hex: "#9775FA", name: "Lavender"), .init(hex: "#74B816", name: "Lime"),
        .init(hex: "#66809E", name: "Slate"), .init(hex: "#495057", name: "Gray"),
    ]
}

/// A grid of the family's colors; picking one saves it for that person.
private struct PersonColorPicker: View {
    let family: FamilyClient
    let name: String
    let memberID: Int
    let current: String?
    let onSaved: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var saving: String?
    @State private var error: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 52), spacing: 14)], spacing: 14) {
                    ForEach(PersonColor.all) { choice in
                        let selected = current?.caseInsensitiveCompare(choice.hex) == .orderedSame
                        Button { save(choice.hex) } label: {
                            ZStack {
                                Circle().fill(Color(eventHex: choice.hex) ?? .gray)
                                if saving == choice.hex {
                                    ProgressView().tint(.white)
                                } else if selected {
                                    Image(systemName: "checkmark").font(.headline.bold()).foregroundStyle(.white)
                                }
                            }
                            .frame(width: 44, height: 44)
                            .overlay(Circle().strokeBorder(Color.primary, lineWidth: selected ? 2 : 0).padding(-4))
                        }
                        .buttonStyle(.plain)
                        .disabled(saving != nil)
                        .accessibilityLabel(choice.name)
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
                .padding()
            }
            .navigationTitle("\(name)’s color")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .alert("Couldn’t change the color", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                Button("OK") {}
            } message: { Text(error ?? "") }
        }
        .presentationDetents([.medium])
    }

    private func save(_ hex: String) {
        guard saving == nil else { return }
        saving = hex
        Task {
            defer { saving = nil }
            do {
                try await family.save("members/\(memberID)", "PATCH", ["color": hex])
                onSaved(hex)
                dismiss()
            } catch {
                self.error = error.localizedDescription
            }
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
