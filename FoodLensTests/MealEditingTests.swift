import SwiftData
import XCTest
@testable import FoodLens

@MainActor
final class MealEditingTests: XCTestCase {
    func testDirectFoodAddAndDuplicateSavePrevention() throws {
        let container = try ModelContainerFactory.makeInMemory()
        let repository = SwiftDataRepository(modelContext: container.mainContext)
        let model = makeValidEditor(repository: repository)

        XCTAssertTrue(model.save())
        XCTAssertFalse(model.save())
        let meals = try repository.fetchMeals(on: model.eatenAt, calendar: .autoupdatingCurrent, timeZone: .autoupdatingCurrent)
        XCTAssertEqual(meals.count, 1)
        XCTAssertEqual(meals.first?.foods.first?.name, "닭가슴살 샐러드")
        XCTAssertEqual(meals.first?.nutritionTotal.energyKcal, 420)
    }

    func testAddingFoodToExistingMealKeepsMealCountAndIncreasesFoodCount() throws {
        let container = try ModelContainerFactory.makeInMemory()
        let repository = SwiftDataRepository(modelContext: container.mainContext)
        let first = makeValidEditor(repository: repository)
        XCTAssertTrue(first.save())
        let meal = try XCTUnwrap(repository.fetchMeals(on: first.eatenAt, calendar: .autoupdatingCurrent, timeZone: .autoupdatingCurrent).first)

        let additional = makeValidEditor(repository: repository, existingMeals: [meal], preselectedMeal: meal)
        additional.name = "토마토"
        additional.energyText = "15"
        XCTAssertTrue(additional.save())

        let meals = try container.mainContext.fetch(FetchDescriptor<MealEntry>())
        let foods = try container.mainContext.fetch(FetchDescriptor<FoodEntry>())
        XCTAssertEqual(meals.count, 1)
        XCTAssertEqual(foods.count, 2)
        XCTAssertEqual(meal.foods.map(\.name).sorted(), ["닭가슴살 샐러드", "토마토"])
    }

    func testNewMealChoiceCreatesSeparateMealEvenWithSameMealType() throws {
        let container = try ModelContainerFactory.makeInMemory()
        let repository = SwiftDataRepository(modelContext: container.mainContext)
        let first = makeValidEditor(repository: repository)
        first.mealType = .lunch
        XCTAssertTrue(first.save())
        let existing = try container.mainContext.fetch(FetchDescriptor<MealEntry>())

        let second = makeValidEditor(repository: repository, existingMeals: existing)
        second.mealType = .lunch
        second.name = "두 번째 점심"
        XCTAssertEqual(second.destination, .newMeal)
        XCTAssertTrue(second.save())

        let meals = try container.mainContext.fetch(FetchDescriptor<MealEntry>())
        XCTAssertEqual(meals.count, 2)
        XCTAssertTrue(meals.allSatisfy { $0.mealType == .lunch })
    }

    func testInvalidValuesDoNotSave() throws {
        let container = try ModelContainerFactory.makeInMemory()
        let repository = SwiftDataRepository(modelContext: container.mainContext)
        let model = makeValidEditor(repository: repository)
        model.amountText = "-1"
        model.energyText = "nan"
        model.proteinText = "inf"

        XCTAssertFalse(model.save())
        XCTAssertTrue(try container.mainContext.fetch(FetchDescriptor<MealEntry>()).isEmpty)
        XCTAssertNotNil(model.message(for: .amount))
        XCTAssertNotNil(model.message(for: .energy))
        XCTAssertNotNil(model.message(for: .protein))
    }

    func testEditUpdatesSnapshotWithoutImplicitPortionScaling() throws {
        let container = try ModelContainerFactory.makeInMemory()
        let repository = SwiftDataRepository(modelContext: container.mainContext)
        let create = makeValidEditor(repository: repository)
        XCTAssertTrue(create.save())
        let meal = try XCTUnwrap(repository.fetchMeals(on: create.eatenAt, calendar: .autoupdatingCurrent, timeZone: .autoupdatingCurrent).first)
        let food = try XCTUnwrap(meal.foods.first)
        let originalNutrition = food.nutritionSnapshot

        let edit = FoodEditorViewModel(repository: repository, mode: .edit(food: food))
        edit.name = "수정 샐러드"
        edit.amountText = "300"
        XCTAssertTrue(edit.save())

        XCTAssertEqual(food.name, "수정 샐러드")
        XCTAssertEqual(food.portion.estimatedAmount, 300)
        XCTAssertEqual(food.nutritionSnapshot, originalNutrition)
    }

    func testEditDraftCancellationLeavesOriginalUntouched() {
        let food = food(name: "원본 음식")
        let draft = FoodEditorViewModel(repository: nil, mode: .edit(food: food))

        draft.name = "저장하지 않은 이름"
        draft.amountText = "999"
        draft.energyText = "9999"

        XCTAssertEqual(food.name, "원본 음식")
        XCTAssertEqual(food.portion.estimatedAmount, 100)
        XCTAssertEqual(food.nutritionSnapshot.energyKcal, 250)
    }

    func testMealEditUpdatesTypeDateAndLocalDayKey() throws {
        let seoul = try XCTUnwrap(TimeZone(identifier: "Asia/Seoul"))
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = seoul
        let original = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 7, day: 11, hour: 20)))
        let changed = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 7, day: 12, hour: 8)))
        let meal = MealEntry(eatenAt: original, mealType: .dinner, foods: [food(name: "아침 음식")], calendar: calendar, timeZone: seoul)

        meal.updateDetails(mealType: .breakfast, eatenAt: changed, note: "변경", calendar: calendar, timeZone: seoul)

        XCTAssertEqual(meal.mealType, .breakfast)
        XCTAssertEqual(meal.eatenAt, changed)
        XCTAssertEqual(meal.localDayKey, LocalDayKey.make(for: changed, calendar: calendar, timeZone: seoul))
        XCTAssertEqual(meal.timeZoneIdentifier, "Asia/Seoul")
    }

    func testFoodDeleteKeepsOtherFoodAndLastFoodDeletesMeal() throws {
        let container = try ModelContainerFactory.makeInMemory()
        let repository = SwiftDataRepository(modelContext: container.mainContext)
        let first = food(name: "밥")
        let second = food(name: "계란")
        let meal = MealEntry(mealType: .lunch, foods: [first, second])
        try repository.insertMeal(meal)

        try repository.deleteFood(first, from: meal)
        XCTAssertEqual(meal.foods.map(\.name), ["계란"])
        XCTAssertEqual(try container.mainContext.fetch(FetchDescriptor<MealEntry>()).count, 1)

        try repository.deleteFood(second, from: meal)
        XCTAssertTrue(try container.mainContext.fetch(FetchDescriptor<MealEntry>()).isEmpty)
        XCTAssertTrue(try container.mainContext.fetch(FetchDescriptor<FoodEntry>()).isEmpty)
    }

    func testMealCascadeDeleteRemovesFoods() throws {
        let container = try ModelContainerFactory.makeInMemory()
        let repository = SwiftDataRepository(modelContext: container.mainContext)
        let meal = MealEntry(mealType: .dinner, foods: [food(name: "파스타"), food(name: "샐러드")])
        try repository.insertMeal(meal)

        try repository.deleteMeal(meal)

        XCTAssertTrue(try container.mainContext.fetch(FetchDescriptor<MealEntry>()).isEmpty)
        XCTAssertTrue(try container.mainContext.fetch(FetchDescriptor<FoodEntry>()).isEmpty)
    }

    func testMealCardPresentationShowsMultipleFoodsForTodayAndHistory() {
        let meal = MealEntry(
            mealType: .lunch,
            foods: [food(name: "간장계란밥"), FoodEntry(
                name: "토마토",
                portion: PortionEstimate(estimatedAmount: 50, minimumAmount: 50, maximumAmount: 50, unit: .gram),
                nutritionSnapshot: NutritionFacts(energyKcal: 15, carbohydrateGrams: 3, proteinGrams: 1, fatGrams: 0),
                nutritionSource: .manual
            )]
        )

        let todayPresentation = MealCardPresentation(meal: meal)
        let historyPresentation = MealCardPresentation(meal: meal)

        XCTAssertEqual(todayPresentation.foods.map(\.name), ["간장계란밥", "토마토"])
        XCTAssertEqual(historyPresentation.foods.map(\.name), ["간장계란밥", "토마토"])
        XCTAssertEqual(todayPresentation.totalEnergyKcal, 265)
        XCTAssertEqual(historyPresentation.foods.count, 2)
    }

    func testMealPersistsAfterRelaunch() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("FoodLensMeals-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let storeURL = directory.appendingPathComponent("FoodLens.store")
        let mealID = UUID()

        try writeMeal(id: mealID, to: storeURL)

        let reopened = try ModelContainerFactory.makePersistent(at: storeURL)
        let repository = SwiftDataRepository(modelContext: reopened.mainContext)
        let meal = try repository.fetchMeal(id: mealID)
        XCTAssertEqual(meal?.foods.first?.name, "영속 음식")
        XCTAssertEqual(meal?.nutritionTotal.energyKcal, 250)
    }

    private func makeValidEditor(
        repository: SwiftDataRepository,
        existingMeals: [MealEntry] = [],
        preselectedMeal: MealEntry? = nil
    ) -> FoodEditorViewModel {
        let model = FoodEditorViewModel(
            repository: repository,
            mode: .create(defaultDate: .now, existingMeals: existingMeals, preselectedMeal: preselectedMeal)
        )
        model.name = "닭가슴살 샐러드"
        model.mealType = .lunch
        model.amountText = "240"
        model.portionUnit = .gram
        model.servingCountText = "1"
        model.energyText = "420"
        model.carbohydrateText = "36"
        model.proteinText = "42"
        model.fatText = "12"
        return model
    }

    private func food(name: String) -> FoodEntry {
        FoodEntry(
            name: name,
            portion: PortionEstimate(estimatedAmount: 100, minimumAmount: 100, maximumAmount: 100, unit: .gram),
            nutritionSnapshot: NutritionFacts(energyKcal: 250, carbohydrateGrams: 30, proteinGrams: 12, fatGrams: 8),
            nutritionSource: .manual
        )
    }

    private func writeMeal(id: UUID, to storeURL: URL) throws {
        let container = try ModelContainerFactory.makePersistent(at: storeURL)
        let repository = SwiftDataRepository(modelContext: container.mainContext)
        try repository.insertMeal(MealEntry(id: id, mealType: .snack, foods: [FoodEntry(
            name: "영속 음식",
            portion: PortionEstimate(estimatedAmount: 100, minimumAmount: 100, maximumAmount: 100, unit: .gram),
            nutritionSnapshot: NutritionFacts(energyKcal: 250, carbohydrateGrams: 30, proteinGrams: 12, fatGrams: 8),
            nutritionSource: .manual
        )]))
    }
}
