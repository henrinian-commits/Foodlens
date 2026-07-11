import XCTest
@testable import FoodLens

@MainActor
final class DailyNutritionCalculatorTests: XCTestCase {
    private let seoul = TimeZone(identifier: "Asia/Seoul")!
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = seoul
        return calendar
    }

    func testSummaryWithGoalCalculatesRemainingAndProgress() throws {
        let date = try makeDate(2026, 7, 11, 12)
        let meal = makeMeal(date: date, type: .lunch, kcal: 600, carbs: 80, protein: 30, fat: 18)
        let goal = NutritionGoal(
            formula: .custom,
            target: NutritionFacts(energyKcal: 2_000, carbohydrateGrams: 250, proteinGrams: 110, fatGrams: 60)
        )

        let summary = DailyNutritionCalculator.calculate(
            for: date,
            meals: [meal],
            goal: goal,
            calendar: calendar,
            timeZone: seoul
        )

        XCTAssertEqual(summary.total.energyKcal, 600)
        XCTAssertEqual(summary.remaining?.energyKcal, 1_400)
        XCTAssertEqual(summary.excess?.energyKcal, 0)
        XCTAssertEqual(summary.energyProgress, 0.3)
    }

    func testSummaryWithoutGoalHasNoInventedBalances() throws {
        let date = try makeDate(2026, 7, 11, 8)
        let summary = DailyNutritionCalculator.calculate(
            for: date,
            meals: [makeMeal(date: date, type: .breakfast, kcal: 320, carbs: 42, protein: 16, fat: 9)],
            goal: nil,
            calendar: calendar,
            timeZone: seoul
        )

        XCTAssertEqual(summary.total.energyKcal, 320)
        XCTAssertNil(summary.target)
        XCTAssertNil(summary.remaining)
        XCTAssertNil(summary.excess)
        XCTAssertNil(summary.energyProgress)
    }

    func testMultipleMealsAreSummed() throws {
        let date = try makeDate(2026, 7, 11, 8)
        let meals = [
            makeMeal(date: date, type: .breakfast, kcal: 300, carbs: 40, protein: 15, fat: 8),
            makeMeal(date: try makeDate(2026, 7, 11, 13), type: .lunch, kcal: 700, carbs: 90, protein: 35, fat: 22)
        ]
        let summary = DailyNutritionCalculator.calculate(
            for: date,
            meals: meals,
            goal: nil,
            calendar: calendar,
            timeZone: seoul
        )

        XCTAssertEqual(summary.mealCount, 2)
        XCTAssertEqual(summary.total, NutritionFacts(energyKcal: 1_000, carbohydrateGrams: 130, proteinGrams: 50, fatGrams: 30))
    }

    func testExcessEnergyIsSeparatedFromRemaining() throws {
        let date = try makeDate(2026, 7, 11, 20)
        let goal = NutritionGoal(
            formula: .custom,
            target: NutritionFacts(energyKcal: 1_800, carbohydrateGrams: 200, proteinGrams: 100, fatGrams: 55)
        )
        let summary = DailyNutritionCalculator.calculate(
            for: date,
            meals: [makeMeal(date: date, type: .dinner, kcal: 2_050, carbs: 230, protein: 105, fat: 70)],
            goal: goal,
            calendar: calendar,
            timeZone: seoul
        )

        XCTAssertEqual(summary.remaining?.energyKcal, 0)
        XCTAssertEqual(summary.excess?.energyKcal, 250)
        XCTAssertGreaterThan(summary.energyProgress ?? 0, 1)
    }

    func testEmptyDateProducesZeroSummary() throws {
        let date = try makeDate(2026, 7, 12, 12)
        let otherDay = makeMeal(date: try makeDate(2026, 7, 11, 23), type: .snack, kcal: 100, carbs: 10, protein: 2, fat: 5)
        let summary = DailyNutritionCalculator.calculate(
            for: date,
            meals: [otherDay],
            goal: nil,
            calendar: calendar,
            timeZone: seoul
        )

        XCTAssertEqual(summary.mealCount, 0)
        XCTAssertEqual(summary.total, .zero)
    }

    func testStoredTimeZoneDayKeyControlsBoundary() throws {
        let instant = try makeDate(2026, 7, 12, 0)
        let utc = TimeZone(secondsFromGMT: 0)!
        var utcCalendar = Calendar(identifier: .gregorian)
        utcCalendar.timeZone = utc
        let meal = MealEntry(
            eatenAt: instant,
            mealType: .snack,
            foods: [makeFood(kcal: 100, carbs: 10, protein: 2, fat: 5)],
            calendar: utcCalendar,
            timeZone: utc
        )

        let seoulSummary = DailyNutritionCalculator.calculate(
            for: instant,
            meals: [meal],
            goal: nil,
            calendar: calendar,
            timeZone: seoul
        )
        let utcSummary = DailyNutritionCalculator.calculate(
            for: instant,
            meals: [meal],
            goal: nil,
            calendar: utcCalendar,
            timeZone: utc
        )

        XCTAssertEqual(seoulSummary.mealCount, 0)
        XCTAssertEqual(utcSummary.mealCount, 1)
    }

    private func makeMeal(date: Date, type: MealType, kcal: Double, carbs: Double, protein: Double, fat: Double) -> MealEntry {
        MealEntry(
            eatenAt: date,
            mealType: type,
            foods: [makeFood(kcal: kcal, carbs: carbs, protein: protein, fat: fat)],
            calendar: calendar,
            timeZone: seoul
        )
    }

    private func makeFood(kcal: Double, carbs: Double, protein: Double, fat: Double) -> FoodEntry {
        FoodEntry(
            name: "테스트 음식",
            portion: PortionEstimate(estimatedAmount: 100, minimumAmount: 100, maximumAmount: 100, unit: .gram),
            nutritionSnapshot: NutritionFacts(energyKcal: kcal, carbohydrateGrams: carbs, proteinGrams: protein, fatGrams: fat),
            nutritionSource: .manual
        )
    }

    private func makeDate(_ year: Int, _ month: Int, _ day: Int, _ hour: Int) throws -> Date {
        try XCTUnwrap(calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour)))
    }
}
