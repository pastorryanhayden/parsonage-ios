import SwiftUI
import WidgetKit

@main
struct ParsonageApp: App {
    @UIApplicationDelegateAdaptor(ParsonageAppDelegate.self) private var appDelegate
    @State private var session = AppSession()
    @Environment(\.scenePhase) private var scenePhase
    private let router = AppRouter.shared

    var body: some Scene {
        WindowGroup {
            Group {
                if session.restoring {
                    ProgressView("Opening Parsonage")
                } else if let account = session.account {
                    HouseholdHome(account: account, session: session, router: router)
                } else {
                    SignInView(session: session)
                }
            }
            .tint(.parsonageGreen)
            .task { await session.restore() }
            .onOpenURL { router.open($0) }
            // Whatever changed in the app shows on the Today widget once you leave.
            .onChange(of: scenePhase) { _, phase in
                if phase == .background { WidgetCenter.shared.reloadAllTimelines() }
            }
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
    let router: AppRouter
    @State private var choice: Household?
    @State private var tab = HomeTab.week
    @State private var composingJournalEntry = false
    @State private var todayRequest = 0

    enum HomeTab: Hashable { case week, calendar, meals, groceries, journal }

    private var households: [Household] { account.memberships.map(\.household) }

    var body: some View {
        if let household = choice ?? households.first {
            let family = FamilyClient(session: session, household: household)
            TabView(selection: $tab) {
                NavigationStack {
                    WeekScreen(session: session, household: household, todayRequest: todayRequest)
                        .toolbar { ToolbarItem(placement: .topBarTrailing) { accountMenu } }
                }
                .tabItem { Label("Week", systemImage: "house") }
                .tag(HomeTab.week)
                NavigationStack {
                    MonthScreen(session: session, household: household)
                        .toolbar { ToolbarItem(placement: .topBarTrailing) { accountMenu } }
                }
                .tabItem { Label("Calendar", systemImage: "calendar") }
                .tag(HomeTab.calendar)
                NavigationStack {
                    MealsView(family: family)
                        .toolbar { ToolbarItem(placement: .topBarTrailing) { accountMenu } }
                }
                .tabItem { Label("Meals", systemImage: "fork.knife") }
                .tag(HomeTab.meals)
                NavigationStack {
                    ShoppingView(family: family)
                        .toolbar { ToolbarItem(placement: .topBarTrailing) { accountMenu } }
                }
                .tabItem { Label("Groceries", systemImage: "cart") }
                .tag(HomeTab.groceries)
                NavigationStack {
                    JournalView(family: family, composing: $composingJournalEntry)
                        .toolbar { ToolbarItem(placement: .topBarTrailing) { accountMenu } }
                }
                .tabItem { Label("Journal", systemImage: "book") }
                .tag(HomeTab.journal)
            }
            .id(household.id)
            // From the app icon's quick action or the Home Screen widget.
            .onAppear(perform: openNewJournalEntryIfAsked)
            .onChange(of: router.wantsNewJournalEntry) { openNewJournalEntryIfAsked() }
            .onAppear(perform: openTodayIfAsked)
            .onChange(of: router.wantsToday) { openTodayIfAsked() }
            // The Today widget shows the family that's showing here.
            .onAppear { shareWithWidget(household) }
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

    /// From the Today widget: the Week tab, back on today.
    private func openTodayIfAsked() {
        guard router.wantsToday else { return }
        router.wantsToday = false
        tab = .week
        todayRequest += 1
    }

    private func shareWithWidget(_ household: Household) {
        guard SharedStore.householdId != household.id else { return }
        SharedStore.householdId = household.id
        SharedStore.todaySnapshot = nil
        WidgetCenter.shared.reloadAllTimelines()
    }

    private func openNewJournalEntryIfAsked() {
        guard router.wantsNewJournalEntry else { return }
        router.wantsNewJournalEntry = false
        tab = .journal
        composingJournalEntry = true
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
