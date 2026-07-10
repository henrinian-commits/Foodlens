import SwiftData
import XCTest
@testable import FoodLens

@MainActor
final class SwiftDataRepositoryTests: XCTestCase {
    func testCoreCRUDAndNutritionSnapshot() throws {
        let container = try ModelContainerFactory.makeInMemory()
        let repository = SwiftDataRepository(modelContext: container.mainContext)
        let seoul = try XCTUnwrap(TimeZone(identifier: "Asia/Seoul"))
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = seoul
        let eatenAt = try XCTUnwrap(
            calendar.date(from: DateComponents(year: 2026, month: 7, day: 11, hour: 12))
        )

        let profile = UserProfile(
            calculationBasis: .male,
            birthYear: 1990,
            heightCentimeters: 175,
            weightKilograms: 70,
            activityLevel: .moderatelyActive,
            managementGoal: .balanced
        )
        try repository.insertUserProfile(profile)
        XCTAssertEqual(try repository.fetchUserProfile()?.id, profile.id)

        let target = NutritionFacts(
            energyKcal: 2_200,
            carbohydrateGrams: 280,
            proteinGrams: 120,
            fatGrams: 67
        )
        let goal = NutritionGoal(
            effectiveFrom: eatenAt,
            formula: .mifflinStJeor,
            target: target
        )
        try repository.insertNutritionGoal(goal)
        XCTAssertEqual(try repository.fetchCurrentGoal(on: eatenAt)?.target, target)

        let snapshot = NutritionFacts(
            energyKcal: 310,
            carbohydrateGrams: 66,
            proteinGrams: 7,
            fatGrams: 2
        )
        let food = FoodEntry(
            name: "잡곡밥",
            portion: PortionEstimate(
                estimatedAmount: 200,
                minimumAmount: 180,
                maximumAmount: 220,
                unit: .gram
            ),
            nutritionSnapshot: snapshot,
            nutritionSource: .seed,
            sourceReferenceID: "seed-mixed-rice"
        )
        let meal = MealEntry(
            eatenAt: eatenAt,
            mealType: .lunch,
            foods: [food],
            calendar: calendar,
            timeZone: seoul
        )
        try repository.insertMeal(meal)

        let fetched = try XCTUnwrap(repository.fetchMeals(on: eatenAt, calendar: calendar, timeZone: seoul).first)
        XCTAssertEqual(fetched.foods.first?.nutritionSnapshot, snapshot)
        XCTAssertEqual(fetched.nutritionTotal, snapshot)
        XCTAssertEqual(fetched.foods.first?.portion.unit, .gram)

        food.updatePortion(
            PortionEstimate(
                estimatedAmount: 180,
                minimumAmount: 160,
                maximumAmount: 200,
                unit: .gram
            )
        )
        try repository.saveChanges()
        XCTAssertEqual(food.nutritionSnapshot, snapshot)

        try repository.deleteMeal(meal)
        XCTAssertTrue(try repository.fetchMeals(on: eatenAt, calendar: calendar, timeZone: seoul).isEmpty)
        XCTAssertTrue(try container.mainContext.fetch(FetchDescriptor<FoodEntry>()).isEmpty)

        try repository.deleteNutritionGoal(goal)
        try repository.deleteUserProfile(profile)
        XCTAssertNil(try repository.fetchCurrentGoal(on: eatenAt))
        XCTAssertNil(try repository.fetchUserProfile())
    }

    func testSettingsCRUD() throws {
        let container = try ModelContainerFactory.makeInMemory()
        let repository = SwiftDataRepository(modelContext: container.mainContext)
        let settings = AppSettings()

        try repository.insertAppSettings(settings)
        XCTAssertEqual(try repository.fetchAppSettings()?.id, settings.id)

        settings.updatePhotoRetention(true)
        try repository.saveChanges()
        XCTAssertEqual(try repository.fetchAppSettings()?.shouldRetainMealPhotos, true)

        try repository.deleteAppSettings(settings)
        XCTAssertNil(try repository.fetchAppSettings())
    }

    func testPersistentStoreCanBeReopened() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("FoodLensTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let storeURL = directory.appendingPathComponent("FoodLens.store")
        let settingsID = UUID()

        try writeSettings(id: settingsID, storeURL: storeURL)

        let reopenedContainer = try ModelContainerFactory.makePersistent(at: storeURL)
        let reopenedRepository = SwiftDataRepository(modelContext: reopenedContainer.mainContext)
        XCTAssertEqual(try reopenedRepository.fetchAppSettings()?.id, settingsID)
    }

    private func writeSettings(id: UUID, storeURL: URL) throws {
        let container = try ModelContainerFactory.makePersistent(at: storeURL)
        let repository = SwiftDataRepository(modelContext: container.mainContext)
        try repository.insertAppSettings(AppSettings(id: id))
    }
}

