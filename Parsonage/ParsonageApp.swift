import SwiftUI

@main
struct ParsonageApp: App {
    @State private var session = AppSession()

    var body: some Scene {
        WindowGroup {
            Group {
                if session.restoring {
                    ProgressView("Opening Parsonage")
                } else if let account = session.account {
                    HouseholdHome(account: account, session: session)
                } else {
                    SignInView(session: session)
                }
            }
            .tint(.parsonageGreen)
            .task { await session.restore() }
        }
    }
}

extension Color {
    static let parsonageGreen = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.55, green: 0.81, blue: 0.65, alpha: 1)
            : UIColor(red: 0.11, green: 0.38, blue: 0.27, alpha: 1)
    })

    init?(eventHex: String) {
        let hex = eventHex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        guard hex.count == 6, let rgb = UInt32(hex, radix: 16) else { return nil }
        self.init(red: Double((rgb >> 16) & 255) / 255, green: Double((rgb >> 8) & 255) / 255, blue: Double(rgb & 255) / 255)
    }
}

struct HouseholdHome: View {
    let account: Account
    let session: AppSession
    @State private var choice: Household?

    private var households: [Household] { account.memberships.map(\.household) }

    var body: some View {
        if let household = choice ?? households.first {
            let family = FamilyClient(session: session, household: household)
            TabView {
                NavigationStack {
                    WeekScreen(session: session, household: household)
                        .toolbar { ToolbarItem(placement: .topBarTrailing) { accountMenu } }
                }
                .tabItem { Label("Week", systemImage: "house") }
                NavigationStack {
                    MonthScreen(session: session, household: household)
                        .toolbar { ToolbarItem(placement: .topBarTrailing) { accountMenu } }
                }
                .tabItem { Label("Calendar", systemImage: "calendar") }
                NavigationStack {
                    MealsView(family: family)
                        .toolbar { ToolbarItem(placement: .topBarTrailing) { accountMenu } }
                }
                .tabItem { Label("Meals", systemImage: "fork.knife") }
                NavigationStack {
                    ShoppingView(family: family)
                        .toolbar { ToolbarItem(placement: .topBarTrailing) { accountMenu } }
                }
                .tabItem { Label("Groceries", systemImage: "cart") }
            }
            .id(household.id)
        } else {
            NavigationStack {
                ContentUnavailableView {
                    Label("A family is needed", systemImage: "person.2")
                } description: {
                    Text("Join or create a family on the Parsonage website, then sign in here again.")
                } actions: {
                    Link("Open Parsonage", destination: URL(string: "https://parsonage.haydenindustries.com/app")!)
                }
                .toolbar { ToolbarItem(placement: .topBarTrailing) { accountMenu } }
            }
        }
    }

    private var accountMenu: some View {
        Menu {
            if let household = choice ?? households.first {
                NavigationLink {
                    FamilyView(family: FamilyClient(session: session, household: household))
                } label: {
                    Label("Family", systemImage: "person.2")
                }
            }
            if households.count > 1 {
                Section("Switch family") {
                    ForEach(households) { household in
                        Button {
                            choice = household
                        } label: {
                            if household == (choice ?? households.first) {
                                Label(household.name, systemImage: "checkmark")
                            } else {
                                Text(household.name)
                            }
                        }
                    }
                }
            }
            Button("Sign out", role: .destructive) { Task { await session.signOut() } }
        } label: {
            Label(account.name, systemImage: "person.crop.circle")
                .labelStyle(.iconOnly)
        }
        .accessibilityLabel("Account")
        .alert("Parsonage", isPresented: Binding(
            get: { session.error != nil && session.account != nil },
            set: { if !$0 { session.error = nil } }
        )) {
            Button("OK") { session.error = nil }
        } message: {
            Text(session.error ?? "")
        }
    }
}
