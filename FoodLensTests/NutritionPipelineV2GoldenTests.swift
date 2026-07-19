import XCTest
@testable import FoodLens

@MainActor
final class NutritionPipelineV2GoldenTests: XCTestCase {
    func testGoldenLocalFoodsResolveWithoutRemote() async throws {
        let provider = StubNutritionProvider()
        let coordinator = NutritionPipelineV2Coordinator(
            pipeline: try NutritionPipelineV2TestSupport.pipeline(provider: provider)
        )
        let foods = [
            NutritionPipelineV2TestSupport.candidate("바나나", amount: 500),
            NutritionPipelineV2TestSupport.candidate("삶은 달걀", amount: 50),
            NutritionPipelineV2TestSupport.candidate("생달걀", amount: 50, needsFoodReview: true),
            NutritionPipelineV2TestSupport.candidate("흰쌀밥", amount: 200)
        ]

        await coordinator.resolve(candidates: foods)

        let resolutions = coordinator.resolutions
        let providerSnapshot = await provider.snapshot()
        XCTAssertEqual(Set(resolutions.values.map(\.state)), [.resolved])
        XCTAssertTrue(resolutions.values.allSatisfy { value in
            value.nutrition.energyKcal > 0
                && value.nutrition.carbohydrateGrams > 0
                && value.nutrition.proteinGrams > 0
                && value.nutrition.fatGrams > 0
        })
        XCTAssertEqual(providerSnapshot.calls, 0)
        XCTAssertEqual(coordinator.foodReviewCount, 1)
        XCTAssertEqual(coordinator.resolvingCount, 0)
        XCTAssertEqual(coordinator.candidates[2].foodReviewState, .needsReview)
        XCTAssertEqual(coordinator.candidates, foods)
    }

    func testCatalogLoadsVersionedOfficialRecords() throws {
        let catalog = try LocalNutritionCatalog.bundled()
        XCTAssertEqual(catalog.records.count, 12)
        XCTAssertEqual(catalog.dataVersion, "mfds-2026-07-17-v1")
        XCTAssertTrue(catalog.records.allSatisfy { !$0.sourceID.isEmpty && !$0.sourceName.isEmpty })
        let names = [
            "흰밥", "쌀밥", "백미밥", "생달걀", "삶은 달걀", "계란후라이",
            "바나나", "사과", "토마토", "우유", "감자", "감자튀김", "닭가슴살", "두부"
        ]
        for name in names {
            let request = NutritionResolutionRequest(
                candidate: NutritionPipelineV2TestSupport.candidate(name),
                generationID: UUID(),
                revision: 0
            )
            guard case .resolved = catalog.lookup(request) else {
                return XCTFail("Expected local catalog match for \(name)")
            }
        }
    }

    func testPizzaWithMultipleRemoteCandidatesNeedsSelection() async throws {
        let response = RemoteNutritionResponse(matches: [
            RemoteNutritionMatch(candidate: NutritionPipelineV2TestSupport.match("치즈 피자"), kind: .exact),
            RemoteNutritionMatch(candidate: NutritionPipelineV2TestSupport.match("고르곤졸라 피자"), kind: .exact)
        ])
        let provider = StubNutritionProvider(behaviors: ["피자": .response(response)])
        let coordinator = try makeCoordinator(provider)

        await coordinator.resolve(candidates: [NutritionPipelineV2TestSupport.candidate("피자")])

        XCTAssertEqual(coordinator.resolutions.values.first?.state, .needsSelection)
        XCTAssertEqual(coordinator.selectionRequiredCount, 1)
        XCTAssertEqual(coordinator.total, .zero)
    }

    func testModifierLossAndGenericFallbackNeverAutoResolve() async throws {
        let base = NutritionPipelineV2TestSupport.match("감자튀김")
        let response = RemoteNutritionResponse(matches: [
            RemoteNutritionMatch(
                candidate: base,
                kind: .genericFallback,
                missingModifiers: ["칠리", "치즈"]
            )
        ])
        let provider = StubNutritionProvider(
            behaviors: ["칠리 치즈 감자튀김": .response(response)]
        )
        let coordinator = try makeCoordinator(provider)

        await coordinator.resolve(candidates: [
            NutritionPipelineV2TestSupport.candidate("칠리 치즈 감자튀김")
        ])

        let resolution = coordinator.resolutions.values.first
        XCTAssertEqual(resolution?.state, .needsSelection)
        XCTAssertEqual(resolution?.missingModifiers, ["칠리", "치즈"])
        XCTAssertEqual(coordinator.total, .zero)
    }

    func testEmptyRemoteResultEndsNotFound() async throws {
        let provider = StubNutritionProvider(defaultBehavior: .response(.empty))
        let coordinator = try makeCoordinator(provider)
        await coordinator.resolve(candidates: [NutritionPipelineV2TestSupport.candidate("없는 음식")])
        XCTAssertEqual(coordinator.resolutions.values.first?.state, .notFound)
        XCTAssertEqual(coordinator.resolvingCount, 0)
    }

    func testRemoteErrorAndUnitMismatchEndInFinalStates() async throws {
        let failedProvider = StubNutritionProvider(defaultBehavior: .failure(.unavailable))
        let failedCoordinator = try makeCoordinator(failedProvider)
        await failedCoordinator.resolve(candidates: [
            NutritionPipelineV2TestSupport.candidate("원격 오류 음식")
        ])
        XCTAssertEqual(failedCoordinator.resolutions.values.first?.state, .failed)
        XCTAssertEqual(failedCoordinator.resolvingCount, 0)

        let liquid = NutritionPipelineV2TestSupport.match("테스트 음료", unit: .milliliter)
        let mismatchProvider = StubNutritionProvider(defaultBehavior: .response(
            .init(matches: [.init(candidate: liquid, kind: .exact)])
        ))
        let mismatchCoordinator = try makeCoordinator(mismatchProvider)
        await mismatchCoordinator.resolve(candidates: [
            NutritionPipelineV2TestSupport.candidate("테스트 음료", unit: .gram)
        ])
        XCTAssertEqual(mismatchCoordinator.resolutions.values.first?.state, .unitMismatch)
        XCTAssertEqual(mismatchCoordinator.resolvingCount, 0)
    }

    func testInjectedCandidateTimeoutEndsFailedWithoutSleeping() async throws {
        let food = NutritionPipelineV2TestSupport.candidate("원격 음식")
        let clock = StubNutritionPipelineClock(timedOutScopes: [.candidate(food.id)])
        let provider = StubNutritionProvider()
        let coordinator = NutritionPipelineV2Coordinator(
            pipeline: try NutritionPipelineV2TestSupport.pipeline(provider: provider, clock: clock)
        )

        await coordinator.resolve(candidates: [food])

        XCTAssertEqual(coordinator.resolutions[food.id]?.state, .failed)
        XCTAssertEqual(coordinator.resolutions[food.id]?.failureReason, "candidate_timeout")
        XCTAssertEqual(coordinator.resolvingCount, 0)
    }

    func testInjectedBatchTimeoutFinalizesEveryRemoteCandidate() async throws {
        let provider = StubNutritionProvider(defaultBehavior: .suspended(.empty))
        let clock = StubNutritionPipelineClock(timesOutAllBatches: true)
        let coordinator = NutritionPipelineV2Coordinator(
            pipeline: try NutritionPipelineV2TestSupport.pipeline(provider: provider, clock: clock)
        )

        await coordinator.resolve(candidates: [
            NutritionPipelineV2TestSupport.candidate("원격 음식 A"),
            NutritionPipelineV2TestSupport.candidate("원격 음식 B")
        ])

        let snapshot = await provider.snapshot()
        XCTAssertEqual(Set(coordinator.resolutions.values.map(\.state)), [.failed])
        XCTAssertEqual(coordinator.resolvingCount, 0)
        XCTAssertLessThanOrEqual(snapshot.calls, 2)
    }

    private func makeCoordinator(_ provider: StubNutritionProvider) throws -> NutritionPipelineV2Coordinator {
        NutritionPipelineV2Coordinator(
            pipeline: try NutritionPipelineV2TestSupport.pipeline(provider: provider)
        )
    }
}
