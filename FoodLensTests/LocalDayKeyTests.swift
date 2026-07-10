import XCTest
@testable import FoodLens

final class LocalDayKeyTests: XCTestCase {
    func testDayKeyUsesProvidedTimeZone() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        let date = try XCTUnwrap(
            calendar.date(from: DateComponents(year: 2026, month: 7, day: 10, hour: 15, minute: 30))
        )
        let utc = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        let seoul = try XCTUnwrap(TimeZone(identifier: "Asia/Seoul"))

        XCTAssertEqual(
            LocalDayKey.make(for: date, calendar: calendar, timeZone: utc),
            "gregorian:2026-07-10"
        )
        XCTAssertEqual(
            LocalDayKey.make(for: date, calendar: calendar, timeZone: seoul),
            "gregorian:2026-07-11"
        )
    }

    func testMealStoresDayContextAtCreation() throws {
        var calendar = Calendar(identifier: .gregorian)
        let seoul = try XCTUnwrap(TimeZone(identifier: "Asia/Seoul"))
        calendar.timeZone = seoul
        let date = try XCTUnwrap(
            calendar.date(from: DateComponents(year: 2026, month: 7, day: 11, hour: 8))
        )

        let meal = MealEntry(
            eatenAt: date,
            mealType: .breakfast,
            calendar: calendar,
            timeZone: seoul
        )

        XCTAssertEqual(meal.localDayKey, "gregorian:2026-07-11")
        XCTAssertEqual(meal.timeZoneIdentifier, "Asia/Seoul")
        XCTAssertEqual(meal.mealType, .breakfast)
    }
}

