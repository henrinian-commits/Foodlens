import XCTest
@testable import FoodLens

@MainActor
final class NutritionPipelineV2RegistryCleanupTests: XCTestCase {
    func testTimeoutDetachesLogicalRegistryAndLateTaskOnlyCleansTombstone() async throws {
        let food = NutritionPipelineV2TestSupport.candidate("고착 음식")
        let match = NutritionPipelineV2TestSupport.match("고착 음식")
        let provider = StubNutritionProvider(defaultBehavior: .nonCooperative(
            .init(matches: [.init(candidate: match, kind: .exact)])
        ))
        let clock = StubNutritionPipelineClock()
        let tracker = NutritionOrphanTaskTracker(maximumTasks: 2)
        let pipeline = try makePipeline(provider: provider, clock: clock, tracker: tracker)
        let coordinator = NutritionPipelineV2Coordinator(pipeline: pipeline)
        coordinator.start(candidates: [food])
        let started = await providerStarted(provider, calls: 1)
        XCTAssertTrue(started)

        await clock.expire(.candidate(food.id))
        await coordinator.waitForCurrentResolution()

        XCTAssertEqual(coordinator.resolutions[food.id]?.failure?.kind, .candidateTimeout)
        XCTAssertEqual(coordinator.resolvingCount, 0)
        let registryAfterTimeout = await pipeline.inFlightSnapshot()
        XCTAssertEqual(registryAfterTimeout, .init(entries: 0, waiters: 0))
        let tombstone = await pipeline.tombstoneSnapshot()
        XCTAssertEqual(tombstone.tombstoneTasks, 1)
        XCTAssertLessThanOrEqual(tombstone.tombstoneTasks, tombstone.maximumTasks)

        await provider.releaseAll()
        let cleaned = await NutritionPipelineV2TestSupport.waitUntil {
            await pipeline.tombstoneSnapshot().tombstoneTasks == 0
        }
        XCTAssertTrue(cleaned)
        XCTAssertEqual(coordinator.resolutions[food.id]?.failure?.kind, .candidateTimeout)
    }

    func testStuckSearchDoesNotBlockDifferentHealthySearch() async throws {
        let slow = NutritionPipelineV2TestSupport.candidate("고착 음식")
        let healthy = NutritionPipelineV2TestSupport.candidate("정상 원격 음식")
        let provider = StubNutritionProvider(behaviors: [
            "고착 음식": .nonCooperative(.init(matches: [
                .init(candidate: NutritionPipelineV2TestSupport.match("고착 음식"), kind: .exact)
            ])),
            "정상 원격 음식": .response(.init(matches: [
                .init(candidate: NutritionPipelineV2TestSupport.match("정상 원격 음식"), kind: .exact)
            ]))
        ])
        let clock = StubNutritionPipelineClock()
        let tracker = NutritionOrphanTaskTracker(maximumTasks: 2)
        let pipeline = try makePipeline(provider: provider, clock: clock, tracker: tracker)
        let coordinator = NutritionPipelineV2Coordinator(pipeline: pipeline)

        coordinator.start(candidates: [slow])
        let slowStarted = await providerStarted(provider, calls: 1)
        XCTAssertTrue(slowStarted)
        await clock.expire(.candidate(slow.id))
        await coordinator.waitForCurrentResolution()
        let registryAfterTimeout = await pipeline.inFlightSnapshot()
        XCTAssertEqual(registryAfterTimeout, .init(entries: 0, waiters: 0))

        await coordinator.resolve(candidates: [healthy])
        XCTAssertEqual(coordinator.resolutions[healthy.id]?.state, .resolved)
        XCTAssertEqual(coordinator.resolvingCount, 0)
        let providerAfterHealthy = await provider.snapshot()
        let registryAfterHealthy = await pipeline.inFlightSnapshot()
        XCTAssertEqual(providerAfterHealthy.calls, 2)
        XCTAssertEqual(registryAfterHealthy, .init(entries: 0, waiters: 0))

        await provider.releaseAll()
        let cleaned = await NutritionPipelineV2TestSupport.waitUntil {
            await pipeline.tombstoneSnapshot().tombstoneTasks == 0
        }
        XCTAssertTrue(cleaned)
        XCTAssertEqual(coordinator.resolutions[healthy.id]?.state, .resolved)
    }

    func testRepeatedTimeoutsRespectTrackerLimitAndNeverGrowPendingKeys() async throws {
        let provider = StubNutritionProvider(defaultBehavior: .nonCooperative(.empty))
        let clock = StubNutritionPipelineClock()
        let tracker = NutritionOrphanTaskTracker(maximumTasks: 2)
        let pipeline = try makePipeline(provider: provider, clock: clock, tracker: tracker)

        for index in 0..<2 {
            let food = NutritionPipelineV2TestSupport.candidate("고착 음식 \(index)")
            let task = Task { await pipeline.resolve(candidates: [food], generationID: UUID()) }
            let started = await providerStarted(provider, calls: index + 1)
            XCTAssertTrue(started)
            await clock.expire(.candidate(food.id))
            let output = await task.value
            XCTAssertEqual(output.first?.failure?.kind, .candidateTimeout)
            let registry = await pipeline.inFlightSnapshot()
            XCTAssertEqual(registry, .init(entries: 0, waiters: 0))
        }

        for index in 0..<20 {
            let output = await pipeline.resolve(
                candidates: [NutritionPipelineV2TestSupport.candidate("추가 음식 \(index)")],
                generationID: UUID()
            )
            XCTAssertEqual(output.first?.failure?.kind, .resourceUnavailable)
            let registry = await pipeline.inFlightSnapshot()
            XCTAssertEqual(registry.entries, 0)
            XCTAssertEqual(registry.pendingKeys, 0)
            XCTAssertEqual(registry.waiters, 0)
            XCTAssertEqual(registry.activeSlots, 0)
        }
        let providerSnapshot = await provider.snapshot()
        let tombstone = await pipeline.tombstoneSnapshot()
        XCTAssertEqual(providerSnapshot.calls, 2)
        XCTAssertEqual(tombstone.tombstoneTasks, 2)
        XCTAssertLessThanOrEqual(tombstone.tombstoneTasks, tombstone.maximumTasks)

        await provider.releaseAll()
        let cleaned = await NutritionPipelineV2TestSupport.waitUntil {
            await pipeline.tombstoneSnapshot().tombstoneTasks == 0
        }
        XCTAssertTrue(cleaned)
    }

    private func makePipeline(
        provider: StubNutritionProvider,
        clock: StubNutritionPipelineClock,
        tracker: NutritionOrphanTaskTracker
    ) throws -> NutritionPipelineV2 {
        NutritionPipelineV2(
            catalog: try LocalNutritionCatalog.bundled(),
            remoteProvider: provider,
            clock: clock,
            inFlightRegistry: NutritionInFlightRegistry(orphanTracker: tracker)
        )
    }

    private func providerStarted(
        _ provider: StubNutritionProvider,
        calls: Int
    ) async -> Bool {
        await NutritionPipelineV2TestSupport.waitUntil {
            let snapshot = await provider.snapshot()
            return snapshot.calls == calls && snapshot.active == calls
        }
    }
}
