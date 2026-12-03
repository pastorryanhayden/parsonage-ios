import SwiftUI

struct CalendarSettings: View {
    let family: FamilyClient
    @State private var name = ""
    @State private var source = ""
    @State private var revision = 0
    @State private var report: String?
    @State private var selection: Int?
    private struct Feed: Decodable, Identifiable {
        let id: Int
        let name: String
        let url: URL
    }
    private struct ImportResult: Decodable {
        let name: String
        let added: Int
        let existing: Int
    }

    var body: some View {
        Loaded(load: { () -> ([NamedRow], [Feed]) in
            async let calendars: [NamedRow] = family.get("named-calendars")
            async let feeds: [Feed] = family.get("calendar-feeds")
            return try await (calendars, feeds)
        }) { calendars, feeds in
            Form {
                Section("Named calendars") {
                    ForEach(calendars) { Text($0.name) }
                    TextField("New calendar name", text: $name)
                    SaveButton(title: "Create calendar") {
                        try await family.save("named-calendars", "POST", ["name": name])
                        name = ""
                        revision += 1
                    }.disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                Section("Import events") {
                    TextField("iCal or Google Calendar link", text: $source)
                        .textInputAutocapitalization(.never).keyboardType(.URL).autocorrectionDisabled()
                    SaveButton(title: "Import into Parsonage") {
                        let results: [ImportResult] = try await family.session.resource("named-calendars/import", household: family.household, method: "POST", fields: ["url": source])
                        report = results.map { "\($0.name) · \($0.added) added, \($0.existing) already imported" }.joined(separator: "\n")
                        source = ""
                        revision += 1
                        family.session.calendarRevision += 1
                    }.disabled(source.trimmingCharacters(in: .whitespaces).isEmpty)
                    if let report { Text(report).font(.footnote) }
                }
                Section {
                    ForEach(feeds) { feed in ShareLink(item: feed.url) { Label(feed.name, systemImage: "square.and.arrow.up") } }
                    Picker("New link for", selection: $selection) {
                        Text("Whole family").tag(nil as Int?)
                        ForEach(calendars) { Text($0.name).tag(Optional($0.id)) }
                    }
                    SaveButton(title: "Create private link") {
                        try await family.save("calendar-feeds", "POST", selection.map { ["named_calendar_id": String($0)] } ?? [:])
                        revision += 1
                    }
                } header: { Text("Private calendar links") } footer: { Text("Anyone with a link can subscribe to that calendar.") }
                WebSettingsLink(title: "File imports, subscriptions and link management", path: "calendar/settings")
            }
        }.id(revision).navigationTitle("Calendar settings")
    }
}
