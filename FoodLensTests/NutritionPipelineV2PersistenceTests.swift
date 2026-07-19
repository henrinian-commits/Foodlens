import SwiftData
import XCTest
@testable import FoodLens

@MainActor
final class NutritionPipelineV2PersistenceTests: XCTestCase {
    func testRemoteResolvedMetadataPreservesMFDSBasisAndQuery() async throws {
        var match = NutritionPipelineV2TestSupport.match(
            "원격 음식",
            id: "MFDS-REMOTE-1",
            basisAmount: 80,
            sourceName: "식품의약품안전처",
            dataVersion: "2026-07"
        )
        match.matchedQuery = "원격 음식"
        let provider = StubNutritionProvider(defaultBehavior: .response(
            .init(matches: [.init(candidate: match, kind: .exact)])
        ))
        let pipeline = NutritionPipelineV2(
            catalogAvailability: .available(try LocalNutritionCatalog(data: Data(
                #"{"schemaVersion":1,"dataVersion":"empty","records":[]}"#.utf8
            ))),
            remoteProvider: provider,
            clock: StubNutritionPipelineClock()
        )
        let output = await pipeline.resolve(
            candidates: [NutritionPipelineV2TestSupport.candidate("원격 음식")],
            generationID: UUID()
        )
        let metadata = try XCTUnwrap(output.first?.sourceMetadata)
        XCTAssertEqual(metadata.sourceKind, .mfds)
        XCTAssertEqual(metadata.sourceID, "MFDS-REMOTE-1")
        XCTAssertEqual(metadata.officialFoodName, "원격 음식")
        XCTAssertEqual(metadata.basis.amount, 80)
        XCTAssertEqual(metadata.basis.unit, .gram)
        XCTAssertEqual(metadata.matchedQuery, "원격 음식")
        XCTAssertEqual(metadata.resolutionMethod, .automaticRemote)
        XCTAssertEqual(metadata.dataVersion, "2026-07")
    }

    func testResolvedMetadataIsComplete() async throws {
        let resolvedAt = Date(timeIntervalSince1970: 1_700_000_000)
        let provider = StubNutritionProvider()
        let pipeline = NutritionPipelineV2(
            catalog: try LocalNutritionCatalog.bundled(),
            remoteProvider: provider,
            clock: StubNutritionPipelineClock(),
            now: { resolvedAt }
        )
        let food = NutritionPipelineV2TestSupport.candidate("바나나", amount: 150)

        let output = await pipeline.resolve(candidates: [food], generationID: UUID())
        let resolution = try XCTUnwrap(output.first)
        let metadata = try XCTUnwrap(resolution.sourceMetadata)

        XCTAssertEqual(metadata.sourceKind, .seed)
        XCTAssertEqual(metadata.sourceID, "R108-037000001-0000")
        XCTAssertEqual(metadata.officialFoodName, "바나나")
        XCTAssertFalse(metadata.sourceDisplayName.isEmpty)
        XCTAssertEqual(metadata.basis.amount, 100)
        XCTAssertEqual(metadata.basis.unit, .gram)
        XCTAssertEqual(metadata.basisNutrition.energyKcal, 77)
        XCTAssertEqual(metadata.matchedQuery, "banana-raw")
        XCTAssertEqual(metadata.canonicalID, "banana-raw")
        XCTAssertEqual(metadata.resolutionMethod, .automaticLocal)
        XCTAssertEqual(metadata.resolvedAt, resolvedAt)
        XCTAssertEqual(metadata.dataVersion, "mfds-2026-07-17-v1")
        XCTAssertNotNil(resolution.calculatedNutrition)
    }

    func testV2SnapshotPersistsAndReopensWithNutritionSourceAndBasis() async throws {
        let pipeline = NutritionPipelineV2(
            catalog: try LocalNutritionCatalog.bundled(),
            remoteProvider: StubNutritionProvider(),
            clock: StubNutritionPipelineClock()
        )
        let food = NutritionPipelineV2TestSupport.candidate("바나나", amount: 150)
        let output = await pipeline.resolve(candidates: [food], generationID: UUID())
        let resolution = try XCTUnwrap(output.first)
        let snapshot = try NutritionV2FoodEntrySnapshot(candidate: food, resolution: resolution)
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("FoodLensV2Persistence-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let storeURL = directory.appendingPathComponent("FoodLens.store")
        let mealID = UUID()

        try write(snapshot: snapshot, mealID: mealID, storeURL: storeURL)

        let reopened = try ModelContainerFactory.makePersistent(at: storeURL)
        let repository = SwiftDataRepository(modelContext: reopened.mainContext)
        let stored = try XCTUnwrap(repository.fetchMeal(id: mealID)?.foods.first)
        XCTAssertEqual(stored.nutritionSnapshot, resolution.nutrition)
        XCTAssertEqual(stored.nutritionSnapshot.energyKcal, 116)
        XCTAssertEqual(stored.sourceReferenceID, "R108-037000001-0000")
        XCTAssertTrue(try XCTUnwrap(stored.sourceDisplayName).contains("식품의약품안전처"))
        XCTAssertTrue(try XCTUnwrap(stored.sourceDisplayName).contains("100g 기준"))
        XCTAssertEqual(stored.nutritionSource, .seed)
        XCTAssertEqual(stored.portion, food.portion)
    }

    private func write(
        snapshot: NutritionV2FoodEntrySnapshot,
        mealID: UUID,
        storeURL: URL
    ) throws {
        let container = try ModelContainerFactory.makePersistent(at: storeURL)
        let repository = SwiftDataRepository(modelContext: container.mainContext)
        let meal = MealEntry(
            id: mealID,
            mealType: .snack,
            foods: [snapshot.makeFoodEntry()]
        )
        try repository.insertMeal(meal)
    }
}
