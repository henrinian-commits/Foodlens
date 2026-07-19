import XCTest
@testable import FoodLens

@MainActor
final class NutritionPipelineV2ConcurrencyTests: XCTestCase {
    func testCancellationCancelsChildrenAndEndsCancelled() async throws {
        let provider = StubNutritionProvider(defaultBehavior: .suspended(.empty))
        let coordinator = try makeCoordinator(provider)
        coordinator.start(candidates: [NutritionPipelineV2TestSupport.candidate("원격 음식")])
        await NutritionPipelineV2TestSupport.waitUntil { await provider.snapshot().active == 1 }

        await coordinator.cancelAndWait()

        let snapshot = await provider.snapshot()
        XCTAssertEqual(coordinator.resolutions.values.first?.state, .cancelled)
        XCTAssertEqual(snapshot.active, 0)
        XCTAssertEqual(coordinator.resolvingCount, 0)
    }

    func testNewGenerationRejectsPreviousAnalysisResult() async throws {
        let id = UUID()
        let oldResponse = RemoteNutritionResponse(matches: [
            RemoteNutritionMatch(candidate: NutritionPipelineV2TestSupport.match("피자"), kind: .exact)
        ])
        let provider = StubNutritionProvider(defaultBehavior: .suspended(oldResponse))
        let coordinator = try makeCoordinator(provider)
        coordinator.start(candidates: [NutritionPipelineV2TestSupport.candidate("피자", id: id)])
        let oldGeneration = coordinator.generation.id
        await NutritionPipelineV2TestSupport.waitUntil { await provider.snapshot().active == 1 }

        coordinator.start(candidates: [
            NutritionPipelineV2TestSupport.candidate("바나나", id: id, amount: 500)
        ])
        await coordinator.waitForCurrentResolution()

        var snapshot = await provider.snapshot()
        XCTAssertNotEqual(coordinator.generation.id, oldGeneration)
        XCTAssertEqual(coordinator.resolutions[id]?.state, .resolved)
        XCTAssertEqual(coordinator.resolutions[id]?.sourceID, "R108-037000001-0000")
        if snapshot.active != 0 {
            await provider.releaseAll()
            await NutritionPipelineV2TestSupport.waitUntil { await provider.snapshot().active == 0 }
            snapshot = await provider.snapshot()
        }
        XCTAssertEqual(snapshot.active, 0)
    }

    func testEditedRevisionRejectsInFlightResult() async throws {
        let food = NutritionPipelineV2TestSupport.candidate("피자")
        let response = RemoteNutritionResponse(matches: [
            RemoteNutritionMatch(candidate: NutritionPipelineV2TestSupport.match("피자"), kind: .exact)
        ])
        let provider = StubNutritionProvider(defaultBehavior: .suspended(response))
        let coordinator = try makeCoordinator(provider)
        coordinator.start(candidates: [food])
        await NutritionPipelineV2TestSupport.waitUntil { await provider.snapshot().active == 1 }

        let edited = NutritionPipelineV2TestSupport.candidate("바나나", id: food.id, amount: 500)
        coordinator.editCandidate(edited)
        await provider.releaseAll()
        await coordinator.waitForCurrentResolution()

        XCTAssertEqual(coordinator.revision(for: food.id), 1)
        XCTAssertEqual(coordinator.resolutions[food.id]?.state, .failed)
        XCTAssertEqual(coordinator.resolutions[food.id]?.failure?.kind, .missingFinalState)
        XCTAssertEqual(coordinator.resolvingCount, 0)
        coordinator.restartCurrentGeneration()
        await coordinator.waitForCurrentResolution()
        XCTAssertEqual(coordinator.resolutions[food.id]?.state, .resolved)
        XCTAssertEqual(coordinator.resolutions[food.id]?.sourceID, "R108-037000001-0000")
    }

    func testThreeCandidateBatchCombinesOnlyResolvedNutrition() async throws {
        let remote = NutritionPipelineV2TestSupport.match("비빔막국수", kcal: 240)
        let provider = StubNutritionProvider(behaviors: [
            "비빔막국수": .response(.init(matches: [.init(candidate: remote, kind: .exact)]))
        ])
        let coordinator = try makeCoordinator(provider)
        let foods = [
            NutritionPipelineV2TestSupport.candidate("바나나", amount: 100),
            NutritionPipelineV2TestSupport.candidate("흰쌀밥", amount: 100),
            NutritionPipelineV2TestSupport.candidate("비빔막국수", amount: 100)
        ]

        await coordinator.resolve(candidates: foods)

        let snapshot = await provider.snapshot()
        XCTAssertEqual(coordinator.resolutions.values.filter { $0.state == .resolved }.count, 3)
        XCTAssertEqual(snapshot.calls, 1)
        XCTAssertEqual(coordinator.total.energyKcal, 77 + 166 + 240, accuracy: 0.001)
        XCTAssertEqual(coordinator.resolvingCount, 0)
    }

    func testBatchIsDeterministicAcrossTwentyRuns() async throws {
        for _ in 0..<20 {
            let match = NutritionPipelineV2TestSupport.match("비빔막국수")
            let provider = StubNutritionProvider(defaultBehavior: .response(
                .init(matches: [.init(candidate: match, kind: .exact)])
            ))
            let coordinator = try makeCoordinator(provider)
            await coordinator.resolve(candidates: [
                NutritionPipelineV2TestSupport.candidate("바나나"),
                NutritionPipelineV2TestSupport.candidate("삶은 달걀"),
                NutritionPipelineV2TestSupport.candidate("비빔막국수")
            ])
            XCTAssertEqual(coordinator.resolvingCount, 0)
            XCTAssertEqual(coordinator.resolutions.values.filter { !$0.state.isFinal }.count, 0)
        }
    }

    func testRemoteBatchNeverExceedsTwoConcurrentCalls() async throws {
        let match = NutritionPipelineV2TestSupport.match("원격 음식")
        let response = RemoteNutritionResponse(matches: [
            .init(candidate: match, kind: .exact)
        ])
        let provider = StubNutritionProvider(defaultBehavior: .suspended(response))
        let coordinator = try makeCoordinator(provider)
        coordinator.start(candidates: [
            NutritionPipelineV2TestSupport.candidate("원격 음식 A"),
            NutritionPipelineV2TestSupport.candidate("원격 음식 B"),
            NutritionPipelineV2TestSupport.candidate("원격 음식 C")
        ])

        await NutritionPipelineV2TestSupport.waitUntil { await provider.snapshot().active == 2 }
        let peakSnapshot = await provider.snapshot()
        XCTAssertEqual(peakSnapshot.maximumActive, 2)
        await provider.releaseAll()
        await NutritionPipelineV2TestSupport.waitUntil { await provider.snapshot().active == 1 }
        await provider.releaseAll()
        await coordinator.waitForCurrentResolution()

        let snapshot = await provider.snapshot()
        XCTAssertEqual(snapshot.calls, 3)
        XCTAssertEqual(snapshot.maximumActive, 2)
        XCTAssertEqual(snapshot.active, 0)
        XCTAssertEqual(coordinator.resolvingCount, 0)
    }

    func testDuplicateCandidateIdentityCreatesOnlyOneRemoteRequest() async throws {
        let food = NutritionPipelineV2TestSupport.candidate("중복 원격 음식")
        let match = NutritionPipelineV2TestSupport.match("중복 원격 음식")
        let provider = StubNutritionProvider(defaultBehavior: .response(
            .init(matches: [.init(candidate: match, kind: .exact)])
        ))
        let coordinator = try makeCoordinator(provider)

        await coordinator.resolve(candidates: [food, food])

        let snapshot = await provider.snapshot()
        XCTAssertEqual(coordinator.candidates.count, 1)
        XCTAssertEqual(snapshot.calls, 1)
        XCTAssertEqual(coordinator.resolvingCount, 0)
    }

    private func makeCoordinator(_ provider: StubNutritionProvider) throws -> NutritionPipelineV2Coordinator {
        NutritionPipelineV2Coordinator(
            pipeline: try NutritionPipelineV2TestSupport.pipeline(provider: provider)
        )
    }
}
