import Foundation

struct Account: Decodable {
    let name: String
    let memberships: [Membership]

    struct Membership: Decodable {
        let household: Household
    }
}

struct Household: Decodable, Identifiable, Equatable {
    let id: Int
    let name: String
}

struct SignInResponse: Decodable {
    let token: String?
    let user: Account?
    let challenge: String?
}

struct FamilyWeek: Decodable {
    let start: String
    let end: String
    let timezone: String
    let days: [Day]

    struct Day: Decodable, Identifiable {
        var id: String { date }
        let date: String
        let weekday: String
        let events: [Event]
        let meals: [Meal]
    }

    struct Event: Decodable, Identifiable {
        let id: String
        var eventId: Int? = nil
        var memberIds: [Int]? = nil
        let title: String
        let allDay: Bool
        let startsAt: Date?
        let endsAt: Date?
        let calendar: String?
        let location: String?
        let notes: String?
        let colors: [String]
    }

    struct Meal: Decodable, Identifiable {
        let id: Int
        let meal: Slot
        let servings: Int?
        let kind: String
        let recipe: Recipe?
        let text: String?

        var title: String { recipe?.name ?? text ?? (kind == "out" ? "Eating out" : "Meal planned") }

        struct Recipe: Decodable {
            let id: Int?
            let name: String
        }

        enum Slot: String, Decodable, CaseIterable {
            case breakfast, lunch, dinner

            var symbol: String {
                switch self {
                case .breakfast: "sun.horizon"
                case .lunch: "sun.max"
                case .dinner: "fork.knife"
                }
            }
        }
    }
}
