import XCTest
@testable import FoodLens

@MainActor
final class NutritionPipelineV2RunIdentityTests: XCTestCase {
    func testSameGenerationRestartAppliesOnlyLatestRun() async throws {
        let resolver = ControlledNutritionBatchResolver()
        let coordinator = NutritionPipelineV2Coordinator(pipeline: resolver)
        let food = NutritionPipelineV2TestSupport.candidate("원격 음식")

        coordinator.start(candidates: [food])
        let runA = coordinator.run.id
        let receivedA = await NutritionPipelineV2TestSupport.waitUntil {
            await resolver.runCount() >= 1
        }
        XCTAssertTrue(receivedA)
        coordinator.restartCurrentGeneration()
        let runB = coordinator.run.id
        XCTAssertNotEqual(runA, runB)
        let receivedB = await NutritionPipelineV2TestSupport.waitUntil {
            await resolver.runCount() >= 2
        }
        XCTAssertTrue(receivedB)

        await resolver.complete(runID: runB, state: .notFound)
        await coordinator.waitForCurrentResolution()
        XCTAssertEqual(coordinator.resolutions[food.id]?.state, .notFound)
        await resolver.complete(runID: runA, state: .failed)
        let oldRunReturned = await NutritionPipelineV2TestSupport.waitUntil {
            await resolver.didReturn(runID: runA)
        }
        XCTAssertTrue(oldRunReturned)
        await Task.yield()

        XCTAssertEqual(coordinator.resolutions[food.id]?.state, .notFound)
        XCTAssertEqual(coordinator.resolutions[food.id]?.runID, runB)
        XCTAssertFalse(coordinator.hasActiveResolutionTask)
    }

    func testPreviousRunCannotClearCurrentResolutionTask() async throws {
        let resolver = ControlledNutritionBatchResolver()
        let coordinator = NutritionPipelineV2Coordinator(pipeline: resolver)
        let food = NutritionPipelineV2TestSupport.candidate("원격 음식")

        coordinator.start(candidates: [food])
        let runA = coordinator.run.id
        let receivedA = await NutritionPipelineV2TestSupport.waitUntil {
            await resolver.runCount() >= 1
        }
        XCTAssertTrue(receivedA)
        coordinator.restartCurrentGeneration()
        let runB = coordinator.run.id
        let receivedB = await NutritionPipelineV2TestSupport.waitUntil {
            await resolver.runCount() >= 2
        }
        XCTAssertTrue(receivedB)

        await resolver.complete(runID: runA, state: .failed)
        await Task.yield()
        XCTAssertTrue(coordinator.hasActiveResolutionTask)
        XCTAssertEqual(coordinator.resolutions[food.id]?.state, .resolving)
        XCTAssertEqual(coordinator.resolutions[food.id]?.runID, runB)

        await resolver.complete(runID: runB, state: .notFound)
        await coordinator.waitForCurrentResolution()
        XCTAssertFalse(coordinator.hasActiveResolutionTask)
        XCTAssertEqual(coordinator.resolutions[food.id]?.state, .notFound)
    }

    func testCancelAndWaitCapturesGenerationRunAndTaskWithoutCancellingNewAnalysis() async {
        let resolver = ControlledNutritionBatchResolver()
        let coordinator = NutritionPipelineV2Coordinator(pipeline: resolver)
        let foodA = NutritionPipelineV2TestSupport.candidate("분석 A")
        coordinator.start(candidates: [foodA])
        let generationA = coordinator.generation.id
        let runA = coordinator.run.id
        let startedA = await NutritionPipelineV2TestSupport.waitUntil {
            await resolver.runCount() == 1
        }
        XCTAssertTrue(startedA)

        let cancellation = Task { await coordinator.cancelAndWait() }
        let cancellationPaused = await NutritionPipelineV2TestSupport.waitUntil {
            await resolver.cancelWasRequested(runID: runA)
        }
        XCTAssertTrue(cancellationPaused)

        let foodB = NutritionPipelineV2TestSupport.candidate("분석 B")
        coordinator.start(candidates: [foodB])
        let generationB = coordinator.generation.id
        let runB = coordinator.run.id
        XCTAssertNotEqual(generationA, generationB)
        XCTAssertNotEqual(runA, runB)
        let startedB = await NutritionPipelineV2TestSupport.waitUntil {
            await resolver.runCount() == 2
        }
        XCTAssertTrue(startedB)

        await resolver.resumeCancellation(runID: runA)
        await cancellation.value

        XCTAssertEqual(coordinator.generation.id, generationB)
        XCTAssertEqual(coordinator.run.id, runB)
        XCTAssertTrue(coordinator.hasActiveResolutionTask)
        XCTAssertEqual(coordinator.resolutions[foodB.id]?.state, .resolving)
        let runBPending = await resolver.isPending(runID: runB)
        XCTAssertTrue(runBPending)

        await resolver.complete(runID: runB, state: .notFound)
        await coordinator.waitForCurrentResolution()
        XCTAssertEqual(coordinator.resolutions[foodB.id]?.state, .notFound)
        XCTAssertEqual(coordinator.resolutions[foodB.id]?.runID, runB)
        XCTAssertFalse(coordinator.hasActiveResolutionTask)
    }
}

private actor ControlledNutritionBatchResolver: NutritionBatchResolver {
    private struct Pending {
        let candidates: [FoodCandidate]
        let generationID: UUID
        let runID: UUID
        let revisions: [UUID: Int]
        let continuation: CheckedContinuation<[CandidateNutritionResolution], Never>
    }

    private var pending: [UUID: Pending] = [:]
    private var receivedRuns: [UUID] = []
    private var returnedRuns = Set<UUID>()
    private var cancelRequests = Set<UUID>()
    private var cancelContinuations: [UUID: CheckedContinuation<Void, Never>] = [:]

    func resolve(
        candidates: [FoodCandidate],
        generationID: UUID,
        runID: UUID,
        revisions: [UUID: Int]
    ) async -> [CandidateNutritionResolution] {
        let output = await withCheckedContinuation { continuation in
            receivedRuns.append(runID)
            pending[runID] = Pending(
                candidates: candidates,
                generationID: generationID,
                runID: runID,
                revisions: revisions,
                continuation: continuation
            )
        }
        returnedRuns.insert(runID)
        return output
    }

    func runCount() -> Int {
        receivedRuns.count
    }

    func didReturn(runID: UUID) -> Bool {
        returnedRuns.contains(runID)
    }

    func cancelInFlight(generationID: UUID, runID: UUID) async {
        cancelRequests.insert(runID)
        await withCheckedContinuation { continuation in
            cancelContinuations[runID] = continuation
        }
        completePending(runID: runID, state: .cancelled)
    }

    func cancelWasRequested(runID: UUID) -> Bool {
        cancelRequests.contains(runID)
    }

    func resumeCancellation(runID: UUID) {
        cancelContinuations.removeValue(forKey: runID)?.resume()
    }

    func isPending(runID: UUID) -> Bool {
        pending[runID] != nil
    }

    func complete(runID: UUID, state: NutritionV2ResolutionState) {
        completePending(runID: runID, state: state)
    }

    private func completePending(runID: UUID, state: NutritionV2ResolutionState) {
        guard let value = pending.removeValue(forKey: runID) else { return }
        let output = value.candidates.map { candidate in
            CandidateNutritionResolution(
                request: NutritionResolutionRequest(
                    candidate: candidate,
                    generationID: value.generationID,
                    runID: value.runID,
                    revision: value.revisions[candidate.id, default: 0]
                ),
                state: state,
                failure: state == .failed
                    ? NutritionResolutionFailure(kind: .network, code: "old_run")
                    : nil
            )
        }
        value.continuation.resume(returning: output)
    }
}
