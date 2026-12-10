import SwiftUI

struct MemberFilter: View {
    let family: FamilyClient
    @Binding var member: Int?
    struct Person: Decodable, Identifiable {
        let id: Int
        let name: String
        let color: String?
    }
    /// "Everyone" shows straight away and the family's chips join it when they
    /// load, so the row never shows a spinner or changes height.
    @State private var people: [Person] = []

    var body: some View {
        ScrollView(.horizontal) {
            HStack {
                chip("Everyone", id: nil, color: nil)
                ForEach(people) { chip($0.name, id: $0.id, color: $0.color) }
            }.padding(.horizontal)
        }
        .scrollIndicators(.hidden)
        .padding(.vertical, 4)
        .task {
            // A failed load keeps whatever chips were already showing.
            if let loaded: [Person] = try? await family.get("members") { people = loaded }
        }
    }

    private func chip(_ title: String, id: Int?, color: String?) -> some View {
        Button {
            member = member == id ? nil : id
        } label: {
            HStack(spacing: 5) {
                if let color { Circle().fill(Color(eventHex: color) ?? .gray).frame(width: 9, height: 9) }
                Text(title)
            }.font(.caption.weight(.medium)).padding(.horizontal, 10).padding(.vertical, 6)
                .background(member == id ? Color.parsonageGreen.opacity(0.18) : Color.secondary.opacity(0.08), in: Capsule())
        }.accessibilityAddTraits(member == id ? .isSelected : [])
    }
}

extension FamilyWeek.Day {
    func filtered(member: Int?, calendar: String? = nil) -> Self {
        let visible = events.filter { event in
            let people = event.memberIds ?? []
            return (member == nil || people.isEmpty || member.map { people.contains($0) } == true)
                && (calendar == nil || event.calendar == calendar)
        }
        return Self(date: date, weekday: weekday, events: visible, meals: meals)
    }
}
