import Foundation
import XCTest
@testable import FoodLens

@MainActor
final class NutritionPipelineV2CoordinatorFinalityTests: XCTestCase {
    func testMissingCandidateResultFinalizesOnlyMissingCandidateAsFailure() async {
        let foods = (0..<3).map { NutritionPipelineV2TestSupport.candidate("음식 \($0)") }
        let diagnostics = RecordingNutritionPipelineDiagnostics()
        let resolver = ImmediateMalformedResolver { candidates, generationID, runID, revisions in
            candidates.prefix(2).map {
                finalResolution($0, generationID, runID, revisions[$0.id, default: 0])
            }
        }
        let coordinator = NutritionPipelineV2Coordinator(
            pipeline: resolver,
            diagnostics: diagnostics
        )

        await coordinator.resolve(candidates: foods)

        XCTAssertEqual(coordinator.resolutions[foods[0].id]?.state, .notFound)
        XCTAssertEqual(coordinator.resolutions[foods[1].id]?.state, .notFound)
        XCTAssertEqual(coordinator.resolutions[foods[2].id]?.failure?.kind, .missingFinalState)
        XCTAssertEqual(coordinator.resolvingCount, 0)
        XCTAssertEqual(diagnostics.snapshot().filter { $0 == .missingCandidateResult }.count, 1)
    }

    func testUnknownCandidateResultIsIgnoredWithoutAffectingKnownCandidate() async {
        let food = NutritionPipelineV2TestSupport.candidate("정상 음식")
        let unknown = NutritionPipelineV2TestSupport.candidate("알 수 없는 음식")
        let diagnostics = RecordingNutritionPipelineDiagnostics()
        let resolver = ImmediateMalformedResolver { candidates, generationID, runID, revisions in
            [
                finalResolution(candidates[0], generationID, runID, revisions[candidates[0].id, default: 0]),
                finalResolution(unknown, generationID, runID, 0)
            ]
        }
        let coordinator = NutritionPipelineV2Coordinator(
            pipeline: resolver,
            diagnostics: diagnostics
        )

        await coordinator.resolve(candidates: [food])

        XCTAssertEqual(coordinator.resolutions[food.id]?.state, .notFound)
        XCTAssertNil(coordinator.resolutions[unknown.id])
        XCTAssertEqual(coordinator.resolvingCount, 0)
        XCTAssertTrue(diagnostics.snapshot().contains(.unknownCandidateResult))
    }

    func testDuplicateCandidateResultsAreRejectedDeterministically() async {
        let food = NutritionPipelineV2TestSupport.candidate("중복 음식")
        let diagnostics = RecordingNutritionPipelineDiagnostics()
        let resolver = ImmediateMalformedResolver { candidates, generationID, runID, revisions in
            let value = finalResolution(
                candidates[0],
                generationID,
                runID,
                revisions[candidates[0].id, default: 0]
            )
            return [value, value]
        }
        let coordinator = NutritionPipelineV2Coordinator(
            pipeline: resolver,
            diagnostics: diagnostics
        )

        await coordinator.resolve(candidates: [food])

        XCTAssertEqual(coordinator.resolutions[food.id]?.failure?.kind, .duplicateCandidateResult)
        XCTAssertEqual(coordinator.resolvingCount, 0)
        XCTAssertTrue(diagnostics.snapshot().contains(.duplicateCandidateResult))
    }

    func testStaleRevisionResultBecomesMissingFinalState() async {
        let food = NutritionPipelineV2TestSupport.candidate("편집 전 음식")
        let diagnostics = RecordingNutritionPipelineDiagnostics()
        let resolver = ControlledRevisionResolver()
        let coordinator = NutritionPipelineV2Coordinator(
            pipeline: resolver,
            diagnostics: diagnostics
        )
        coordinator.start(candidates: [food])
        let started = await NutritionPipelineV2TestSupport.waitUntil { await resolver.isWaiting }
        XCTAssertTrue(started)

        coordinator.editCandidate(NutritionPipelineV2TestSupport.candidate(
            "편집 후 음식",
            id: food.id
        ))
        await resolver.complete()
        await coordinator.waitForCurrentResolution()

        XCTAssertEqual(coordinator.resolutions[food.id]?.failure?.kind, .missingFinalState)
        XCTAssertEqual(coordinator.resolutions[food.id]?.revision, 1)
        XCTAssertEqual(coordinator.resolvingCount, 0)
        let codes = diagnostics.snapshot()
        XCTAssertTrue(codes.contains(.staleRevisionResult))
        XCTAssertTrue(codes.contains(.missingCandidateResult))
    }

    func testNonFinalResolverOutputCannotLeaveSpinnerOrTask() async {
        let food = NutritionPipelineV2TestSupport.candidate("비정상 상태 음식")
        let diagnostics = RecordingNutritionPipelineDiagnostics()
        let resolver = ImmediateMalformedResolver { candidates, generationID, runID, revisions in
            [CandidateNutritionResolution(
                request: NutritionResolutionRequest(
                    candidate: candidates[0],
                    generationID: generationID,
                    runID: runID,
                    revision: revisions[candidates[0].id, default: 0]
                ),
                state: .resolving
            )]
        }
        let coordinator = NutritionPipelineV2Coordinator(
            pipeline: resolver,
            diagnostics: diagnostics
        )

        await coordinator.resolve(candidates: [food])

        XCTAssertEqual(coordinator.resolutions[food.id]?.failure?.kind, .invalidFinalState)
        XCTAssertEqual(coordinator.resolvingCount, 0)
        XCTAssertFalse(coordinator.hasActiveResolutionTask)
        XCTAssertTrue(diagnostics.snapshot().contains(.invalidFinalState))
    }
}

private struct ImmediateMalformedResolver: NutritionBatchResolver {
    typealias Builder = @Sendable (
        [FoodCandidate], UUID, UUID, [UUID: Int]
    ) -> [CandidateNutritionResolution]

    let builder: Builder

    init(builder: @escaping Builder) {
        self.builder = builder
    }

    func resolve(
        candidates: [FoodCandidate],
        generationID: UUID,
        runID: UUID,
        revisions: [UUID: Int]
    ) async -> [CandidateNutritionResolution] {
        builder(candidates, generationID, runID, revisions)
    }
}

private actor ControlledRevisionResolver: NutritionBatchResolver {
    private struct Pending {
        let candidate: FoodCandidate
        let generationID: UUID
        let runID: UUID
        let revision: Int
        let continuation: CheckedContinuation<[CandidateNutritionResolution], Never>
    }

    private var pending: Pending?
    var isWaiting: Bool { pending != nil }

    func resolve(
        candidates: [FoodCandidate],
        generationID: UUID,
        runID: UUID,
        revisions: [UUID: Int]
    ) async -> [CandidateNutritionResolution] {
        await withCheckedContinuation { continuation in
            let candidate = candidates[0]
            pending = Pending(
                candidate: candidate,
                generationID: generationID,
                runID: runID,
                revision: revisions[candidate.id, default: 0],
                continuation: continuation
            )
        }
    }

    func complete() {
        guard let pending else { return }
        self.pending = nil
        pending.continuation.resume(returning: [finalResolution(
            pending.candidate,
            pending.generationID,
            pending.runID,
            pending.revision
        )])
    }
}

private final class RecordingNutritionPipelineDiagnostics:
    NutritionPipelineV2DiagnosticLogging,
    @unchecked Sendable {
    private let lock = NSLock()
    private var codes: [NutritionPipelineV2DiagnosticCode] = []

    func record(_ code: NutritionPipelineV2DiagnosticCode) {
        lock.lock()
        codes.append(code)
        lock.unlock()
    }

    func snapshot() -> [NutritionPipelineV2DiagnosticCode] {
        lock.lock()
        defer { lock.unlock() }
        return codes
    }
}

private func finalResolution(
    _ candidate: FoodCandidate,
    _ generationID: UUID,
    _ runID: UUID,
    _ revision: Int
) -> CandidateNutritionResolution {
    CandidateNutritionResolution(
        request: NutritionResolutionRequest(
            candidate: candidate,
            generationID: generationID,
            runID: runID,
            revision: revision
        ),
        state: .notFound
    )
}
