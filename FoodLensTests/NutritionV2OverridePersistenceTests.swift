import XCTest
@testable import FoodLens

@MainActor
final class NutritionV2OverridePersistenceTests: XCTestCase {
    func testAutomaticLocalSnapshotIsNotOverridden() async throws {
        let food = NutritionPipelineV2TestSupport.candidate("바나나")
        let pipeline = NutritionPipelineV2(
            catalog: try LocalNutritionCatalog.bundled(),
            remoteProvider: StubNutritionProvider(),
            clock: StubNutritionPipelineClock()
        )
        let output = await pipeline.resolve(candidates: [food], generationID: UUID())
        let resolution = try XCTUnwrap(output.first)
        let entry = try NutritionV2FoodEntrySnapshot(
            candidate: food,
            resolution: resolution
        ).makeFoodEntry()
        XCTAssertEqual(resolution.sourceMetadata?.resolutionMethod, .automaticLocal)
        XCTAssertFalse(entry.isNutritionOverridden)
    }

    func testAutomaticRemoteSnapshotIsNotOverridden() async throws {
        let (food, resolution) = try await remoteResolution(method: .automaticRemote)
        let entry = try NutritionV2FoodEntrySnapshot(
            candidate: food,
            resolution: resolution
        ).makeFoodEntry()
        XCTAssertFalse(entry.isNutritionOverridden)
    }

    func testUserSelectedSnapshotIsOverridden() async throws {
        let (food, resolution) = try await remoteResolution(method: .userSelected)
        let entry = try NutritionV2FoodEntrySnapshot(
            candidate: food,
            resolution: resolution
        ).makeFoodEntry()
        XCTAssertEqual(resolution.sourceMetadata?.sourceKind, .mfds)
        XCTAssertTrue(entry.isNutritionOverridden)
    }

    func testManualSnapshotIsOverridden() async throws {
        let (food, resolution) = try await remoteResolution(
            method: .manual,
            sourceKind: .manual
        )
        let entry = try NutritionV2FoodEntrySnapshot(
            candidate: food,
            resolution: resolution
        ).makeFoodEntry()
        XCTAssertEqual(resolution.sourceMetadata?.sourceKind, .manual)
        XCTAssertTrue(entry.isNutritionOverridden)
    }

    func testUserSelectedSnapshotPersistsOverrideAndSourceAfterReopen() async throws {
        let (food, resolution) = try await remoteResolution(method: .userSelected)
        let snapshot = try NutritionV2FoodEntrySnapshot(
            candidate: food,
            resolution: resolution
        )
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("FoodLensV2Override-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let storeURL = directory.appendingPathComponent("FoodLens.store")
        let mealID = UUID()
        try write(snapshot: snapshot, mealID: mealID, storeURL: storeURL)

        let reopened = try ModelContainerFactory.makePersistent(at: storeURL)
        let repository = SwiftDataRepository(modelContext: reopened.mainContext)
        let stored = try XCTUnwrap(repository.fetchMeal(id: mealID)?.foods.first)
        XCTAssertTrue(stored.isNutritionOverridden)
        XCTAssertEqual(stored.sourceReferenceID, "MFDS-USER-SELECTED")
        XCTAssertTrue(try XCTUnwrap(stored.sourceDisplayName).contains("식품의약품안전처"))
        XCTAssertTrue(try XCTUnwrap(stored.sourceDisplayName).contains("100g 기준"))
        XCTAssertEqual(stored.nutritionSnapshot, resolution.nutrition)
        XCTAssertGreaterThan(stored.nutritionSnapshot.energyKcal, 0)
        XCTAssertGreaterThan(stored.nutritionSnapshot.carbohydrateGrams, 0)
        XCTAssertGreaterThan(stored.nutritionSnapshot.proteinGrams, 0)
        XCTAssertGreaterThan(stored.nutritionSnapshot.fatGrams, 0)
    }

    private func remoteResolution(
        method: NutritionV2ResolutionMethod,
        sourceKind: NutritionSource = .mfds
    ) async throws -> (FoodCandidate, CandidateNutritionResolution) {
        let food = NutritionPipelineV2TestSupport.candidate("사용자 선택 음식", amount: 125)
        var match = NutritionPipelineV2TestSupport.match(
            "사용자 선택 음식",
            id: "MFDS-USER-SELECTED",
            sourceName: "식품의약품안전처",
            dataVersion: "2026-07"
        )
        match.matchedQuery = "사용자 선택 음식"
        let provider = StubNutritionProvider(defaultBehavior: .response(
            .init(matches: [.init(candidate: match, kind: .exact)])
        ))
        let emptyCatalog = try LocalNutritionCatalog(data: Data(
            #"{"schemaVersion":1,"dataVersion":"empty","records":[]}"#.utf8
        ))
        let pipeline = NutritionPipelineV2(
            catalog: emptyCatalog,
            remoteProvider: provider,
            clock: StubNutritionPipelineClock()
        )
        let output = await pipeline.resolve(candidates: [food], generationID: UUID())
        let automatic = try XCTUnwrap(output.first)
        let metadata = try XCTUnwrap(automatic.sourceMetadata)
        let selectedMetadata = NutritionV2SourceMetadata(
            sourceKind: sourceKind,
            sourceID: metadata.sourceID,
            officialFoodName: metadata.officialFoodName,
            sourceDisplayName: metadata.sourceDisplayName,
            basis: metadata.basis,
            basisNutrition: metadata.basisNutrition,
            matchedQuery: metadata.matchedQuery,
            canonicalID: metadata.canonicalID,
            resolutionMethod: method,
            resolvedAt: metadata.resolvedAt,
            dataVersion: metadata.dataVersion
        )
        let resolution = CandidateNutritionResolution(
            request: NutritionResolutionRequest(
                candidate: food,
                generationID: automatic.generationID,
                runID: automatic.runID,
                revision: automatic.revision
            ),
            state: .resolved,
            calculatedNutrition: automatic.calculatedNutrition,
            sourceMetadata: selectedMetadata,
            candidates: automatic.candidates
        )
        return (food, resolution)
    }

    private func write(
        snapshot: NutritionV2FoodEntrySnapshot,
        mealID: UUID,
        storeURL: URL
    ) throws {
        let container = try ModelContainerFactory.makePersistent(at: storeURL)
        let repository = SwiftDataRepository(modelContext: container.mainContext)
        try repository.insertMeal(MealEntry(
            id: mealID,
            mealType: .snack,
            foods: [snapshot.makeFoodEntry()]
        ))
    }
}
