import XCTest
@testable import FoodLens

@MainActor
final class AnalysisCoordinatorV2ProductionTests: XCTestCase {
    func testBanana500GramsResolvesLocallyWithoutRemote() async throws {
        let (coordinator, provider, _) = try makeCoordinator([
            food("바나나", amount: 500)
        ])
        await resolve(coordinator)
        await assertResolved(coordinator, remote: provider)
    }

    func testBoiledEgg50GramsResolvesLocallyWithoutReviewWarnings() async throws {
        let (coordinator, provider, _) = try makeCoordinator([
            food("삶은 달걀", amount: 50)
        ])
        await resolve(coordinator)
        await assertResolved(coordinator, remote: provider)
        XCTAssertEqual(coordinator.foodReviewCount, 0)
        XCTAssertEqual(coordinator.portionReviewCount, 0)
    }

    func testRawEggNutritionIsIndependentFromFoodReview() async throws {
        let (coordinator, provider, _) = try makeCoordinator([
            food("생달걀", amount: 50, needsFoodReview: true)
        ])
        await resolve(coordinator)
        await assertResolved(coordinator, remote: provider)
        XCTAssertEqual(coordinator.foodReviewCount, 1)
        XCTAssertEqual(coordinator.nutritionResolvingCount, 0)
    }

    func testWhiteRice200GramsResolvesLocallyWithoutRemote() async throws {
        let (coordinator, provider, _) = try makeCoordinator([
            food("흰쌀밥", amount: 200)
        ])
        await resolve(coordinator)
        await assertResolved(coordinator, remote: provider)
        XCTAssertEqual(coordinator.candidates.first?.nutrition.energyKcal, 332)
    }

    func testPizzaNeedsSelectionThenUserSelectionUpdatesCardAndTotal() async throws {
        let first = match("치즈 피자", id: "PIZZA-1", kcal: 250)
        let second = match("고르곤졸라 피자", id: "PIZZA-2", kcal: 280)
        let provider = StubNutritionProvider(behaviors: [
            "피자": .response(.init(matches: [
                .init(candidate: first, kind: .exact),
                .init(candidate: second, kind: .exact)
            ]))
        ])
        let (coordinator, _, _) = try makeCoordinator([food("피자")], provider: provider)
        await resolve(coordinator)

        XCTAssertEqual(coordinator.candidates.first?.nutritionState, .needsSelection)
        XCTAssertEqual(coordinator.total, .zero)
        XCTAssertTrue(coordinator.selectNutrition(
            candidateID: coordinator.candidates[0].id,
            match: second
        ))
        XCTAssertEqual(coordinator.candidates.first?.nutritionState, .selectedMatch)
        XCTAssertGreaterThan(coordinator.total.energyKcal, 0)
        let resolution = coordinator.nutritionResolution(candidateID: coordinator.candidates[0].id)
        XCTAssertEqual(resolution?.sourceMetadata?.resolutionMethod, .userSelected)
        let entry = try NutritionV2FoodEntrySnapshot(
            candidate: coordinator.candidates[0],
            resolution: XCTUnwrap(resolution)
        ).makeFoodEntry()
        XCTAssertTrue(entry.isNutritionOverridden)
    }

    func testModifierLossKeepsMissingModifiersAndNeverAutoApplies() async throws {
        let fries = match("감자튀김", id: "FRIES")
        let provider = StubNutritionProvider(behaviors: [
            "칠리 치즈 감자튀김": .response(.init(matches: [
                .init(
                    candidate: fries,
                    kind: .genericFallback,
                    missingModifiers: ["칠리", "치즈"]
                )
            ]))
        ])
        let (coordinator, _, _) = try makeCoordinator([
            food("칠리 치즈 감자튀김")
        ], provider: provider)
        await resolve(coordinator)

        XCTAssertEqual(coordinator.candidates.first?.nutritionState, .needsSelection)
        XCTAssertEqual(coordinator.nutritionMissingModifiers(
            candidateID: coordinator.candidates[0].id
        ), ["치즈", "칠리"])
        XCTAssertEqual(coordinator.total, .zero)
        XCTAssertEqual(coordinator.nutritionResolvingCount, 0)
    }

    func testRemoteEmptyEndsNotFoundAndAllowsManualEntry() async throws {
        let (coordinator, _, _) = try makeCoordinator([
            food("없는 음식")
        ], provider: StubNutritionProvider(defaultBehavior: .response(.empty)))
        await resolve(coordinator)
        XCTAssertEqual(coordinator.candidates.first?.nutritionState, .notFound)
        XCTAssertEqual(coordinator.nutritionResolvingCount, 0)

        var manual = coordinator.candidates[0]
        manual.nutrition = facts(kcal: 123)
        coordinator.applyManualCandidate(manual)
        XCTAssertEqual(coordinator.candidates.first?.nutritionState, .manual)
        XCTAssertGreaterThan(coordinator.total.energyKcal, 0)
    }

    func testRemoteTimeoutPreservesGeminiCandidateAndEndsSpinner() async throws {
        let candidate = food("느린 음식")
        let provider = StubNutritionProvider(defaultBehavior: .nonCooperative(.empty))
        let clock = StubNutritionPipelineClock()
        let (coordinator, _, _) = try makeCoordinator(
            [candidate],
            provider: provider,
            clock: clock
        )
        coordinator.start()
        let started = await NutritionPipelineV2TestSupport.waitUntil {
            await provider.snapshot().active == 1
        }
        XCTAssertTrue(started)
        await clock.expire(.candidate(candidate.id))
        await coordinator.waitForNutritionResolution()

        XCTAssertEqual(coordinator.candidates.first?.name, candidate.name)
        XCTAssertEqual(coordinator.candidates.first?.portion, candidate.portion)
        XCTAssertEqual(coordinator.candidates.first?.nutritionState, .timeout)
        XCTAssertEqual(coordinator.nutritionResolvingCount, 0)
        let registry = await coordinator.nutritionRegistrySnapshot()
        XCTAssertEqual(registry, .init(entries: 0, waiters: 0))
        await provider.releaseAll()
    }

    func testResourceUnavailableIsRetryableFinalPresentation() async throws {
        let provider = StubNutritionProvider(defaultBehavior: .failure(.resourceUnavailable))
        let (coordinator, _, _) = try makeCoordinator([food("과부하 음식")], provider: provider)
        await resolve(coordinator)
        XCTAssertEqual(coordinator.candidates.first?.nutritionState, .resourceUnavailable)
        XCTAssertEqual(coordinator.nutritionResolvingCount, 0)
        XCTAssertNotNil(coordinator.candidates.first?.nutritionErrorMessage)
    }

    func testNameEditRejectsOldResultAndResolvesOnlyEditedCandidate() async throws {
        let old = food("느린 원격 음식")
        let provider = StubNutritionProvider(defaultBehavior: .nonCooperative(.init(matches: [
            .init(candidate: match("느린 원격 음식"), kind: .exact)
        ])))
        let (coordinator, _, _) = try makeCoordinator([old], provider: provider)
        coordinator.start()
        let started = await NutritionPipelineV2TestSupport.waitUntil {
            await provider.snapshot().active == 1
        }
        XCTAssertTrue(started)

        var edited = coordinator.candidates[0]
        edited.name = "바나나"
        edited.searchName = "바나나"
        edited.searchTerms = ["바나나"]
        coordinator.updateCandidate(edited)
        await coordinator.waitForNutritionResolution()
        XCTAssertEqual(coordinator.candidates.first?.name, "바나나")
        XCTAssertEqual(coordinator.candidates.first?.nutritionState, .automaticMatch)
        XCTAssertEqual(coordinator.candidates.first?.nutritionSource, .seed)
        await provider.releaseAll()
        await Task.yield()
        XCTAssertEqual(coordinator.candidates.first?.name, "바나나")
        XCTAssertEqual(coordinator.candidates.first?.nutritionSource, .seed)
    }

    func testTenRapidRetriesCoalesceOneIdenticalProviderCall() async throws {
        let provider = StubNutritionProvider(defaultBehavior: .nonCooperative(.init(matches: [
            .init(candidate: match("재검색 음식"), kind: .exact)
        ])))
        let (coordinator, _, _) = try makeCoordinator([food("재검색 음식")], provider: provider)
        coordinator.start()
        let started = await NutritionPipelineV2TestSupport.waitUntil {
            await provider.snapshot().active == 1
        }
        XCTAssertTrue(started)
        for _ in 0..<10 {
            coordinator.searchNutrition(candidateID: coordinator.candidates[0].id)
            await Task.yield()
        }
        let coalesced = await NutritionPipelineV2TestSupport.waitUntil {
            await coordinator.nutritionRegistrySnapshot().waiters == 1
        }
        XCTAssertTrue(coalesced)
        let peak = await provider.snapshot()
        XCTAssertEqual(peak.calls, 1)
        XCTAssertEqual(peak.maximumActive, 1)
        await provider.releaseAll()
        await coordinator.waitForNutritionResolution()
        XCTAssertEqual(coordinator.candidates.first?.nutritionState, .automaticMatch)
    }

    private func makeCoordinator(
        _ candidates: [FoodCandidate],
        provider: StubNutritionProvider = StubNutritionProvider(),
        clock: any NutritionPipelineClock = ContinuousNutritionPipelineClock()
    ) throws -> (AnalysisCoordinator, StubNutritionProvider, NutritionPipelineV2) {
        let pipeline = NutritionPipelineV2(
            catalog: try LocalNutritionCatalog.bundled(),
            remoteProvider: provider,
            clock: clock
        )
        let coordinator = AnalysisCoordinator(
            image: preparedImage,
            analyzer: ProductionV2Analyzer(candidates: candidates),
            repository: nil,
            nutritionPipeline: pipeline
        )
        return (coordinator, provider, pipeline)
    }

    private func resolve(_ coordinator: AnalysisCoordinator) async {
        coordinator.start()
        _ = await NutritionPipelineV2TestSupport.waitUntil { !coordinator.candidates.isEmpty }
        await coordinator.waitForNutritionResolution()
    }

    private func assertResolved(
        _ coordinator: AnalysisCoordinator,
        remote provider: StubNutritionProvider
    ) async {
        XCTAssertEqual(coordinator.candidates.first?.nutritionState, .automaticMatch)
        XCTAssertGreaterThan(coordinator.total.energyKcal, 0)
        XCTAssertGreaterThan(coordinator.total.carbohydrateGrams, 0)
        XCTAssertGreaterThan(coordinator.total.proteinGrams, 0)
        XCTAssertGreaterThan(coordinator.total.fatGrams, 0)
        XCTAssertEqual(coordinator.nutritionResolvingCount, 0)
        let snapshot = await provider.snapshot()
        XCTAssertEqual(snapshot.calls, 0)
    }

    private func food(
        _ name: String,
        amount: Double = 100,
        needsFoodReview: Bool = false
    ) -> FoodCandidate {
        NutritionPipelineV2TestSupport.candidate(
            name,
            amount: amount,
            needsFoodReview: needsFoodReview
        )
    }

    private func match(
        _ name: String,
        id: String = "REMOTE",
        kcal: Double = 200
    ) -> NutritionMatchCandidate {
        NutritionPipelineV2TestSupport.match(name, id: id, kcal: kcal)
    }

    private func facts(kcal: Double) -> NutritionFacts {
        NutritionFacts(
            energyKcal: kcal,
            carbohydrateGrams: 20,
            proteinGrams: 10,
            fatGrams: 5
        )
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

private struct ProductionV2Analyzer: FoodImageAnalyzer {
    let candidates: [FoodCandidate]

    func analyze(_ image: PreparedImage) async throws -> FoodAnalysisResult {
        FoodAnalysisResult(candidates: candidates)
    }
}
