import XCTest
@testable import Parsonage

final class MonthWeekLayoutTests: XCTestCase {
    func testMultiDayEventSharesOneLaneAndCrowdedDaysCountHiddenEvents() {
        let trip = event("trip", allDay: true)
        let practice = event("practice")
        let rehearsal = event("rehearsal")
        let layout = MonthWeekLayout(days: [
            [], [trip, practice, rehearsal], [trip], [trip], [], [], []
        ], visibleLanes: 2)

        let bar = layout.bars.first { $0.id == trip.id }
        XCTAssertEqual(bar?.first, 1)
        XCTAssertEqual(bar?.last, 3)
        XCTAssertEqual(bar?.lane, 0)
        XCTAssertEqual(layout.hidden, [0, 1, 0, 0, 0, 0, 0])
    }

    func testThreeDayPlacesOverlappingEventsSideBySideAndClipsOvernight() throws {
        let day = try XCTUnwrap(CalendarDates.date("2026-12-03"))
        func appointment(_ title: String, from: Int, until: Int) -> FamilyWeek.Event {
            FamilyWeek.Event(id: title, title: title, allDay: false,
                             startsAt: day.addingTimeInterval(Double(from * 3600)),
                             endsAt: day.addingTimeInterval(Double(until * 3600)),
                             calendar: nil, location: nil, notes: nil, colors: [])
        }
        let events = [appointment("Overnight", from: -1, until: 2), appointment("Early", from: 1, until: 3),
                      appointment("Later", from: 3, until: 4)]
        let schedule = FamilyWeek.Day(date: "2026-12-03", weekday: "Thursday", events: events, meals: [])
        let slots = TimedPlacement.layout(day: schedule, zone: CalendarDates.utc)
        XCTAssertEqual(slots.map(\.start), [0, 60, 180])
        XCTAssertEqual(slots.map(\.lane), [0, 1, 0])
        XCTAssertEqual(slots.map(\.count), [2, 2, 1])
    }

    func testCalendarGridKeepsDateKeysStableAndFitsTheAPIWindow() throws {
        let month = try XCTUnwrap(CalendarDates.date("2026-12-01"))
        let grid = CalendarDates.monthGrid(month)
        XCTAssertEqual(grid.count, 35)
        XCTAssertEqual(CalendarDates.key(try XCTUnwrap(grid.first)), "2026-11-29")
        XCTAssertEqual(CalendarDates.key(try XCTUnwrap(grid.last)), "2027-01-02")
    }

    func testWeekDecodesTimedEventsAndMultipleMealSlots() throws {
        let body = """
        {
          "start":"2026-12-03", "end":"2026-12-09", "timezone":"America/Chicago",
          "days":[{"date":"2026-12-03","weekday":"Thursday","events":[{
            "id":"12:2026-12-03","title":"Practice","all_day":false,
            "date":"2026-12-03","end_date":"2026-12-03","starts_at":"2026-12-03T15:30:00-06:00",
            "ends_at":null,"calendar":"School","colors":["#123456"]
          }],"meals":[
            {"id":1,"meal":"lunch","kind":"meal","recipe":{"name":"Soup"}},
            {"id":2,"meal":"dinner","kind":"out","text":null}
          ]}]
        }
        """
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        decoder.dateDecodingStrategy = .iso8601
        let week = try decoder.decode(FamilyWeek.self, from: Data(body.utf8))
        XCTAssertEqual(week.days[0].events[0].startsAt, ISO8601DateFormatter().date(from: "2026-12-03T21:30:00Z"))
        XCTAssertEqual(week.days[0].events[0].colors, ["#123456"])
        XCTAssertEqual(week.days[0].meals.map(\.title), ["Soup", "Eating out"])
        XCTAssertEqual(week.days[0].events[0].occurrenceDate, "2026-12-03")
        XCTAssertNil(week.days[0].events[0].repeats)
    }

    func testARepeatKnowsWhichDayItIsForDeleting() throws {
        let body = """
        {"id":"7:2026-12-15","event_id":7,"title":"Piano","all_day":false,"date":"2026-12-15",
         "repeats":true,"read_only":false,"starts_at":"2026-12-15T16:00:00-06:00","ends_at":null,
         "calendar":null,"colors":[]}
        """
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        decoder.dateDecodingStrategy = .iso8601
        let piano = try decoder.decode(FamilyWeek.Event.self, from: Data(body.utf8))
        XCTAssertEqual(piano.eventId, 7)
        XCTAssertEqual(piano.occurrenceDate, "2026-12-15")
        XCTAssertEqual(piano.repeats, true)
        XCTAssertEqual(piano.readOnly, false)
        XCTAssertEqual(event("9:2026-12-20").occurrenceDate, "2026-12-20")
        XCTAssertNil(event("Untitled").occurrenceDate)
    }

    private func event(_ title: String, allDay: Bool = false) -> FamilyWeek.Event {
        FamilyWeek.Event(
            id: title, title: title, allDay: allDay,
            startsAt: nil, endsAt: nil, calendar: nil, location: nil, notes: nil, colors: []
        )
    }
}

/// The grocery run is changed in place while shopping, so the list never jumps.
final class GroceryRunTests: XCTestCase {
    private func run(_ json: String) throws -> StoreRun {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(StoreRun.self, from: Data(json.utf8))
    }

    private func item(_ id: Int, _ name: String, status: String = "needed", store: String = "1", recipes: String = "[]") -> String {
        #"{"id": \#(id), "grocery_item": {"id": \#(id + 100), "name": "\#(name)", "section_id": 5}, "qty": null, "unit": null, "note": null, "status": "\#(status)", "store_id": \#(store), "recipes": \#(recipes)}"#
    }

    func testCheckingOffChangesTheItemWhereItIsAndReadsItsRecipes() throws {
        var groceries = try run(#"""
        {"either": [],
         "sections": [{"section": {"id": 5, "name": "Dairy"}, "items": [\#(item(2, "Cheese", recipes: #"[{"id": 7, "name": "Tacos", "note": "shredded cheddar"}]"#)), \#(item(3, "Milk", store: "null"))]},
                      {"section": {"id": 6, "name": "Produce"}, "items": [\#(item(1, "Bananas", store: "null"))]}],
         "in_cart": []}
        """#)

        XCTAssertEqual(groceries.sections[0].items[0].recipes?.first?.label, "Tacos (shredded cheddar)")

        groceries.update(2) { $0.status = "in_cart" }
        groceries.update(1) { $0.status = "in_cart"; $0.storeId = 1 }

        XCTAssertEqual(groceries.sections[0].items.map(\.id), [2, 3])
        XCTAssertTrue(groceries.sections[0].items[0].inCart)
        XCTAssertEqual(groceries.sections[1].items.first?.storeId, 1)
        XCTAssertEqual(groceries.leftCount, 1)
        XCTAssertEqual(groceries.cartCount, 2)
    }

    func testAFreshLoadKeepsThisTripsCheckedItemsInTheirAisle() throws {
        let before = try run(#"""
        {"either": [], "sections": [{"section": {"id": 5, "name": "Dairy"}, "items": [\#(item(2, "Cheese")), \#(item(3, "Milk"))]}], "in_cart": []}
        """#)
        var fresh = try run(#"""
        {"either": [], "sections": [{"section": {"id": 5, "name": "Dairy"}, "items": [\#(item(4, "Butter")), \#(item(3, "Milk"))]}],
         "in_cart": [\#(item(2, "Cheese", status: "in_cart")), \#(item(9, "Eggs", status: "in_cart"))]}
        """#)

        fresh.keepInPlace([2], from: before)

        XCTAssertEqual(fresh.sections[0].items.map(\.id), [4, 2, 3]) // Butter, Cheese, Milk
        XCTAssertEqual(fresh.inCart.map(\.id), [9])                  // checked on an earlier trip
    }
}

/// Each person has a color, so the calendar shows the title alone and keeps the name for VoiceOver and taps.
final class EventLabelTests: XCTestCase {
    private func decode(_ json: String) throws -> FamilyWeek.Event {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(FamilyWeek.Event.self, from: Data(json.utf8))
    }

    func testTheCalendarShowsTheTitleWithoutTheName() throws {
        let event = try decode(#"""
        {"id": "958:2026-12-16", "title": "Noah: Renflexus", "display_title": "Renflexus", "who": "Noah",
         "all_day": false, "starts_at": null, "ends_at": null, "calendar": null, "location": null, "notes": null, "colors": ["#2563EB"]}
        """#)
        XCTAssertEqual(event.label, "Renflexus")
        XCTAssertEqual(event.spokenLabel, "Noah: Renflexus")
    }

    func testOlderServersAndWholeFamilyEventsReadPlainly() throws {
        let event = try decode(#"""
        {"id": "1", "title": "Cantata", "all_day": true, "starts_at": null, "ends_at": null,
         "calendar": null, "location": null, "notes": null, "colors": []}
        """#)
        XCTAssertEqual(event.label, "Cantata")
        XCTAssertEqual(event.spokenLabel, "Cantata")
    }
}
