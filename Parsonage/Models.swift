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
        /// The day this occurrence starts on (YYYY-MM-DD), for skipping one repeat.
        var date: String? = nil
        var repeats: Bool? = nil
        var readOnly: Bool? = nil
        let title: String
        let allDay: Bool
        let startsAt: Date?
        let endsAt: Date?
        let calendar: String?
        let location: String?
        let notes: String?
        let colors: [String]
        /// The title without a leading "Noah: " that names family members; older servers leave it out.
        var displayTitle: String? = nil
        /// Who it's for by name ("Darci and Addie"), or nil for the whole family.
        var who: String? = nil

        /// What the calendar shows: the title, without the person's name in front.
        /// Each person has a color, so the name is only spoken or shown on tap.
        var label: String {
            if let displayTitle, !displayTitle.isEmpty { return displayTitle }
            return title
        }

        /// The name and the title together, for VoiceOver and the pointer on a Mac ("Noah: Renflexus").
        var spokenLabel: String {
            guard let who, !who.isEmpty else { return label }
            return "\(who): \(label)"
        }

        /// The day this occurrence starts on; older responses only carry it in the id ("12:2026-12-14").
        var occurrenceDate: String? {
            date ?? id.split(separator: ":", maxSplits: 1).dropFirst().first.map(String.init)
        }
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
