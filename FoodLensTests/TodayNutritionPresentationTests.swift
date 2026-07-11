import SwiftData
import XCTest
@testable import FoodLens

@MainActor
final class TodayNutritionPresentationTests: XCTestCase {
    func testNoGoalDoesNotExposeInventedTargets() {
        let presentation = TodayNutritionPresentation(goal: nil)

        XCTAssertNil(presentation.target)
        XCTAssertNil(presentation.remainingEnergyKcal)
        XCTAssertTrue(presentation.nutrientItems.isEmpty)
    }

    func testStoredGoalIsPresentedWithoutReplacement() {
        let storedTarget = NutritionFacts(
            energyKcal: 1_873,
            carbohydrateGrams: 213,
            proteinGrams: 97,
            fatGrams: 65
        )
        let goal = NutritionGoal(formula: .mifflinStJeor, target: storedTarget)
        let presentation = TodayNutritionPresentation(goal: goal)

        XCTAssertEqual(presentation.target, storedTarget)
        XCTAssertEqual(presentation.remainingEnergyKcal, 1_873)
        XCTAssertEqual(presentation.nutrientItems.map(\.target), [213, 97, 65])
    }

    func testGoalBranchPersistsAcrossRelaunch() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("FoodLensToday-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let storeURL = directory.appendingPathComponent("FoodLens.store")

        try writeSkippedState(to: storeURL)
        XCTAssertNil(try readPresentation(from: storeURL).target)

        let storedTarget = NutritionFacts(
            energyKcal: 2_041,
            carbohydrateGrams: 234,
            proteinGrams: 101,
            fatGrams: 71
        )
        try writeGoal(storedTarget, to: storeURL)

        let relaunched = try readPresentation(from: storeURL)
        XCTAssertEqual(relaunched.target, storedTarget)
        XCTAssertEqual(relaunched.nutrientItems.map(\.target), [234, 101, 71])
    }

    private func writeSkippedState(to storeURL: URL) throws {
        let container = try ModelContainerFactory.makePersistent(at: storeURL)
        let repository = SwiftDataRepository(modelContext: container.mainContext)
        try repository.skipOnboarding()
    }

    private func writeGoal(_ target: NutritionFacts, to storeURL: URL) throws {
        let container = try ModelContainerFactory.makePersistent(at: storeURL)
        let repository = SwiftDataRepository(modelContext: container.mainContext)
        try repository.insertNutritionGoal(
            NutritionGoal(formula: .mifflinStJeor, target: target)
        )
    }

    private func readPresentation(from storeURL: URL) throws -> TodayNutritionPresentation {
        let container = try ModelContainerFactory.makePersistent(at: storeURL)
        let repository = SwiftDataRepository(modelContext: container.mainContext)
        return TodayNutritionPresentation(
            goal: try repository.fetchCurrentGoal(on: .distantFuture)
        )
    }
}
