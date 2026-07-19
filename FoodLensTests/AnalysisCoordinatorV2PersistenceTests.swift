import SwiftData
import XCTest
@testable import FoodLens

@MainActor
final class AnalysisCoordinatorV2PersistenceTests: XCTestCase {
    func testPortionOnlyEditRecalculatesWithoutRemoteSearch() async throws {
        let provider = StubNutritionProvider()
        let coordinator = try makeCoordinator(
            candidates: [candidate("바나나", amount: 100)],
            provider: provider,
            repository: nil
        )
        await resolve(coordinator)
        let initial = coordinator.total.energyKcal
        var edited = coordinator.candidates[0]
        edited.portion = PortionEstimate(
            estimatedAmount: 200,
            minimumAmount: 180,
            maximumAmount: 220,
            unit: .gram
        )
        coordinator.updateCandidate(edited)

        XCTAssertEqual(coordinator.total.energyKcal, initial * 2)
        XCTAssertEqual(coordinator.candidates.first?.nutritionState, .automaticMatch)
        let providerSnapshot = await provider.snapshot()
        XCTAssertEqual(providerSnapshot.calls, 0)
    }

    func testUserSelectedSnapshotPersistsAfterStoreReopen() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let storeURL = directory.appendingPathComponent("FoodLens.store")
        let container = try ModelContainerFactory.makePersistent(at: storeURL)
        let repository = SwiftDataRepository(modelContext: container.mainContext)
        let selected = NutritionPipelineV2TestSupport.match(
            "선택 피자",
            id: "MFDS-PIZZA",
            kcal: 250
        )
        let provider = StubNutritionProvider(defaultBehavior: .response(.init(matches: [
            .init(candidate: selected, kind: .modifierLoss)
        ])))
        let coordinator = try makeCoordinator(
            candidates: [candidate("피자")],
            provider: provider,
            repository: repository
        )
        await resolve(coordinator)
        XCTAssertTrue(coordinator.selectNutrition(
            candidateID: coordinator.candidates[0].id,
            match: selected
        ))
        XCTAssertTrue(coordinator.save(
            destination: .newMeal,
            mealType: .dinner,
            eatenAt: .now,
            existingMeals: []
        ))

        let reopened = try ModelContainerFactory.makePersistent(at: storeURL)
        let food = try XCTUnwrap(
            reopened.mainContext.fetch(FetchDescriptor<FoodEntry>()).first
        )
        XCTAssertTrue(food.isNutritionOverridden)
        XCTAssertEqual(food.sourceReferenceID, "MFDS-PIZZA")
        XCTAssertEqual(food.nutritionSource, .mfds)
        XCTAssertGreaterThan(food.nutritionSnapshot.energyKcal, 0)
        XCTAssertGreaterThan(food.nutritionSnapshot.carbohydrateGrams, 0)
        XCTAssertGreaterThan(food.nutritionSnapshot.proteinGrams, 0)
        XCTAssertGreaterThan(food.nutritionSnapshot.fatGrams, 0)
    }

    func testManualSnapshotPersistsAfterStoreReopen() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let storeURL = directory.appendingPathComponent("FoodLens.store")
        let container = try ModelContainerFactory.makePersistent(at: storeURL)
        let repository = SwiftDataRepository(modelContext: container.mainContext)
        let coordinator = try makeCoordinator(
            candidates: [candidate("직접 입력 음식")],
            provider: StubNutritionProvider(defaultBehavior: .response(.empty)),
            repository: repository
        )
        await resolve(coordinator)
        var manual = coordinator.candidates[0]
        manual.nutrition = NutritionFacts(
            energyKcal: 321,
            carbohydrateGrams: 30,
            proteinGrams: 20,
            fatGrams: 10
        )
        coordinator.applyManualCandidate(manual)
        XCTAssertTrue(coordinator.save(
            destination: .newMeal,
            mealType: .snack,
            eatenAt: .now,
            existingMeals: []
        ))

        let reopened = try ModelContainerFactory.makePersistent(at: storeURL)
        let food = try XCTUnwrap(
            reopened.mainContext.fetch(FetchDescriptor<FoodEntry>()).first
        )
        XCTAssertTrue(food.isNutritionOverridden)
        XCTAssertEqual(food.nutritionSource, .manual)
        XCTAssertNil(food.sourceReferenceID)
        XCTAssertEqual(food.nutritionSnapshot.energyKcal, 321)
        XCTAssertEqual(food.nutritionSnapshot.carbohydrateGrams, 30)
        XCTAssertEqual(food.nutritionSnapshot.proteinGrams, 20)
        XCTAssertEqual(food.nutritionSnapshot.fatGrams, 10)
    }

    func testScreenCancellationDoesNotWriteSwiftDataAndEndsResolving() async throws {
        let container = try ModelContainerFactory.makeInMemory()
        let repository = SwiftDataRepository(modelContext: container.mainContext)
        let provider = StubNutritionProvider(defaultBehavior: .suspended(.empty))
        let coordinator = try makeCoordinator(
            candidates: [candidate("취소 음식")],
            provider: provider,
            repository: repository
        )
        coordinator.start()
        let started = await NutritionPipelineV2TestSupport.waitUntil {
            await provider.snapshot().active == 1
        }
        XCTAssertTrue(started)
        await coordinator.cancelNutritionResolution()
        coordinator.cancel()

        XCTAssertTrue(try container.mainContext.fetch(FetchDescriptor<MealEntry>()).isEmpty)
        XCTAssertTrue(try container.mainContext.fetch(FetchDescriptor<FoodEntry>()).isEmpty)
        XCTAssertEqual(coordinator.nutritionResolvingCount, 0)
        let registry = await coordinator.nutritionRegistrySnapshot()
        XCTAssertEqual(registry, .init(entries: 0, waiters: 0))
    }

    private func makeCoordinator(
        candidates: [FoodCandidate],
        provider: StubNutritionProvider,
        repository: SwiftDataRepository?
    ) throws -> AnalysisCoordinator {
        AnalysisCoordinator(
            image: preparedImage,
            analyzer: ProductionPersistenceAnalyzer(candidates: candidates),
            repository: repository,
            nutritionPipeline: NutritionPipelineV2(
                catalog: try LocalNutritionCatalog.bundled(),
                remoteProvider: provider,
                clock: StubNutritionPipelineClock()
            )
        )
    }

    private func resolve(_ coordinator: AnalysisCoordinator) async {
        coordinator.start()
        _ = await NutritionPipelineV2TestSupport.waitUntil { !coordinator.candidates.isEmpty }
        await coordinator.waitForNutritionResolution()
    }

    private func candidate(_ name: String, amount: Double = 100) -> FoodCandidate {
        NutritionPipelineV2TestSupport.candidate(name, amount: amount)
    }

    private func temporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("FoodLensProductionV2-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private var preparedImage: PreparedImage {
        PreparedImage(
            jpegData: Data([0xFF, 0xD8, 0xFF, 0xD9]),
            pixelWidth: 10,
            pixelHeight: 10,
            byteCount: 4,
            mimeType: "image/jpeg",
            preprocessingVersion: "test",
            originalPixelWidth: 10,
            originalPixelHeight: 10
        )
    }
}

private struct ProductionPersistenceAnalyzer: FoodImageAnalyzer {
    let candidates: [FoodCandidate]

    func analyze(_ image: PreparedImage) async throws -> FoodAnalysisResult {
        FoodAnalysisResult(candidates: candidates)
    }
}
