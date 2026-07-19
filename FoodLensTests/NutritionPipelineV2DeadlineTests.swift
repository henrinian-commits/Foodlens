import XCTest
@testable import FoodLens

@MainActor
final class NutritionPipelineV2DeadlineTests: XCTestCase {
    func testCandidateDeadlineReturnsBeforeNonCooperativeProviderAndIgnoresLateResult() async throws {
        let food = NutritionPipelineV2TestSupport.candidate("느린 원격 음식")
        let match = NutritionPipelineV2TestSupport.match("느린 원격 음식")
        let provider = StubNutritionProvider(defaultBehavior: .nonCooperative(
            .init(matches: [.init(candidate: match, kind: .exact)])
        ))
        let clock = StubNutritionPipelineClock()
        let pipeline = try makePipeline(provider: provider, clock: clock)
        let coordinator = NutritionPipelineV2Coordinator(pipeline: pipeline)

        coordinator.start(candidates: [food])
        let providerStarted = await NutritionPipelineV2TestSupport.waitUntil {
            await provider.snapshot().active == 1
        }
        XCTAssertTrue(providerStarted)
        await clock.expire(.candidate(food.id))
        await coordinator.waitForCurrentResolution()

        XCTAssertEqual(coordinator.resolutions[food.id]?.failure?.kind, .candidateTimeout)
        XCTAssertEqual(coordinator.resolvingCount, 0)
        var registry = await pipeline.inFlightSnapshot()
        XCTAssertEqual(registry.entries, 0)
        XCTAssertEqual(registry.waiters, 0)
        XCTAssertEqual(registry.pendingKeys, 0)
        XCTAssertEqual(registry.activeSlots, 0)
        let tombstoneAfterTimeout = await pipeline.tombstoneSnapshot()
        XCTAssertEqual(tombstoneAfterTimeout.tombstoneTasks, 1)

        await provider.releaseAll()
        let registryCleaned = await NutritionPipelineV2TestSupport.waitUntil {
            await pipeline.inFlightSnapshot().entries == 0
        }
        XCTAssertTrue(registryCleaned)
        registry = await pipeline.inFlightSnapshot()
        XCTAssertEqual(registry, .init(entries: 0, waiters: 0))
        let tombstoneAfterCompletion = await pipeline.tombstoneSnapshot()
        XCTAssertEqual(tombstoneAfterCompletion.tombstoneTasks, 0)
        XCTAssertEqual(coordinator.resolutions[food.id]?.failure?.kind, .candidateTimeout)
    }

    func testTenRapidRestartsCoalesceOneProviderCallAndCleanRegistry() async throws {
        let food = NutritionPipelineV2TestSupport.candidate("재시작 원격 음식")
        let match = NutritionPipelineV2TestSupport.match("재시작 원격 음식")
        let provider = StubNutritionProvider(defaultBehavior: .nonCooperative(
            .init(matches: [.init(candidate: match, kind: .exact)])
        ))
        let clock = StubNutritionPipelineClock()
        let pipeline = try makePipeline(provider: provider, clock: clock)
        let coordinator = NutritionPipelineV2Coordinator(pipeline: pipeline)

        coordinator.start(candidates: [food])
        let providerStarted = await NutritionPipelineV2TestSupport.waitUntil {
            await provider.snapshot().active == 1
        }
        XCTAssertTrue(providerStarted)
        for _ in 0..<10 {
            coordinator.restartCurrentGeneration()
            await Task.yield()
        }
        let coalesced = await NutritionPipelineV2TestSupport.waitUntil {
            let snapshot = await pipeline.inFlightSnapshot()
            return snapshot.entries == 1
                && snapshot.activeSlots == 1
                && snapshot.waiters == 11
        }
        XCTAssertTrue(coalesced)

        let peak = await provider.snapshot()
        XCTAssertEqual(peak.calls, 1)
        XCTAssertEqual(peak.maximumActive, 1)
        await provider.releaseAll()
        await coordinator.waitForCurrentResolution()
        XCTAssertEqual(coordinator.resolutions[food.id]?.state, .resolved)
        XCTAssertEqual(coordinator.resolutions[food.id]?.runID, coordinator.run.id)
        let finalRegistry = await pipeline.inFlightSnapshot()
        XCTAssertEqual(finalRegistry, .init(entries: 0, waiters: 0))
    }

    func testBatchDeadlinePreservesCompletedLocalAndRemoteResults() async throws {
        let pizzaMatches = RemoteNutritionResponse(matches: [
            .init(candidate: NutritionPipelineV2TestSupport.match("치즈 피자"), kind: .exact),
            .init(candidate: NutritionPipelineV2TestSupport.match("고르곤졸라 피자"), kind: .exact)
        ])
        let slowMatch = NutritionPipelineV2TestSupport.match("느린 복합 음식")
        let provider = StubNutritionProvider(behaviors: [
            "피자": .response(pizzaMatches),
            "느린 복합 음식": .nonCooperative(
                .init(matches: [.init(candidate: slowMatch, kind: .exact)])
            )
        ])
        let clock = StubNutritionPipelineClock()
        let pipeline = NutritionPipelineV2(
            catalog: try LocalNutritionCatalog.bundled(),
            remoteProvider: provider,
            clock: clock,
            maximumRemoteConcurrency: 1
        )
        let generationID = UUID()
        let runID = UUID()
        let foods = [
            NutritionPipelineV2TestSupport.candidate("바나나"),
            NutritionPipelineV2TestSupport.candidate("피자"),
            NutritionPipelineV2TestSupport.candidate("느린 복합 음식")
        ]
        let task = Task {
            await pipeline.resolve(
                candidates: foods,
                generationID: generationID,
                runID: runID,
                revisions: [:]
            )
        }
        let slowProviderStarted = await NutritionPipelineV2TestSupport.waitUntil {
            let snapshot = await provider.snapshot()
            return snapshot.calls == 2 && snapshot.active == 1
        }
        XCTAssertTrue(slowProviderStarted)
        let batchDeadlineRegistered = await NutritionPipelineV2TestSupport.waitUntil {
            await clock.waiterCount(for: .batch(runID)) == 1
        }
        XCTAssertTrue(batchDeadlineRegistered)

        await clock.expire(.batch(runID))
        let output = await task.value
        XCTAssertEqual(output.map(\.candidateID), foods.map(\.id))
        XCTAssertEqual(output[0].state, .resolved)
        XCTAssertEqual(output[1].state, .needsSelection)
        XCTAssertEqual(output[2].failure?.kind, .batchTimeout)
        XCTAssertEqual(output.filter { !$0.state.isFinal }.count, 0)
        let registryAfterBatchTimeout = await pipeline.inFlightSnapshot()
        XCTAssertEqual(registryAfterBatchTimeout, .init(entries: 0, waiters: 0))

        await provider.releaseAll()
        let tombstoneCleaned = await NutritionPipelineV2TestSupport.waitUntil {
            await pipeline.tombstoneSnapshot().tombstoneTasks == 0
        }
        XCTAssertTrue(tombstoneCleaned)
    }

    func testCancelAndAwaitDoesNotWaitForNonCooperativeProvider() async throws {
        let food = NutritionPipelineV2TestSupport.candidate("취소 비협조 음식")
        let provider = StubNutritionProvider(defaultBehavior: .nonCooperative(.empty))
        let clock = StubNutritionPipelineClock()
        let pipeline = try makePipeline(provider: provider, clock: clock)
        let coordinator = NutritionPipelineV2Coordinator(pipeline: pipeline)
        coordinator.start(candidates: [food])
        let providerStarted = await NutritionPipelineV2TestSupport.waitUntil {
            await provider.snapshot().active == 1
        }
        XCTAssertTrue(providerStarted)

        await coordinator.cancelAndWait()

        XCTAssertEqual(coordinator.resolutions[food.id]?.state, .cancelled)
        XCTAssertEqual(coordinator.resolvingCount, 0)
        let providerSnapshot = await provider.snapshot()
        XCTAssertEqual(providerSnapshot.active, 1)
        let registryAfterCancel = await pipeline.inFlightSnapshot()
        let tombstoneAfterCancel = await pipeline.tombstoneSnapshot()
        XCTAssertEqual(registryAfterCancel, .init(entries: 0, waiters: 0))
        XCTAssertEqual(tombstoneAfterCancel.tombstoneTasks, 1)
        await provider.releaseAll()
        let registryCleaned = await NutritionPipelineV2TestSupport.waitUntil {
            await pipeline.inFlightSnapshot().entries == 0
        }
        XCTAssertTrue(registryCleaned)
    }

    func testRegistryBoundsDifferentGenerationProviderCallsAtTwo() async throws {
        let match = NutritionPipelineV2TestSupport.match("원격 음식")
        let provider = StubNutritionProvider(defaultBehavior: .nonCooperative(
            .init(matches: [.init(candidate: match, kind: .exact)])
        ))
        let clock = StubNutritionPipelineClock()
        let tracker = NutritionOrphanTaskTracker(maximumTasks: 8)
        let registry = NutritionInFlightRegistry(orphanTracker: tracker)
        let pipeline = NutritionPipelineV2(
            catalog: try LocalNutritionCatalog.bundled(),
            remoteProvider: provider,
            clock: clock,
            inFlightRegistry: registry
        )
        let tasks = (0..<6).map { index in
            Task {
                await pipeline.resolve(
                    candidates: [NutritionPipelineV2TestSupport.candidate("원격 음식 \(index)")],
                    generationID: UUID()
                )
            }
        }

        for expectedCalls in stride(from: 2, through: 6, by: 2) {
            let reachedLimit = await NutritionPipelineV2TestSupport.waitUntil {
                let snapshot = await provider.snapshot()
                return snapshot.calls == expectedCalls && snapshot.active == 2
            }
            XCTAssertTrue(reachedLimit)
            let peakSnapshot = await provider.snapshot()
            XCTAssertEqual(peakSnapshot.maximumActive, 2)
            await provider.releaseAll()
        }
        for task in tasks {
            let output = await task.value
            XCTAssertEqual(output.first?.state, .resolved)
        }
        let finalProvider = await provider.snapshot()
        let finalRegistry = await pipeline.inFlightSnapshot()
        XCTAssertEqual(finalProvider.active, 0)
        XCTAssertEqual(finalRegistry, .init(entries: 0, waiters: 0))
    }

    private func makePipeline(
        provider: StubNutritionProvider,
        clock: StubNutritionPipelineClock
    ) throws -> NutritionPipelineV2 {
        NutritionPipelineV2(
            catalog: try LocalNutritionCatalog.bundled(),
            remoteProvider: provider,
            clock: clock
        )
    }
}
