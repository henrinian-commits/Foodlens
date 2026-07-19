import Foundation

@MainActor
final class NutritionPipelineV2Coordinator {
    private struct ResolutionTaskHandle {
        let token: UUID
        let generationID: UUID
        let runID: UUID
        let task: Task<Void, Never>
    }

    private let resolver: any NutritionBatchResolver
    private let diagnostics: any NutritionPipelineV2DiagnosticLogging
    private(set) var generation = NutritionResolutionGeneration()
    private(set) var run = NutritionResolutionRunID()
    private(set) var candidates: [FoodCandidate] = []
    private(set) var resolutions: [UUID: CandidateNutritionResolution] = [:]
    private var revisions: [UUID: Int] = [:]
    private var resolutionTaskHandle: ResolutionTaskHandle?
    private var resolutionTaskHandles: [UUID: ResolutionTaskHandle] = [:]

    init(
        pipeline: any NutritionBatchResolver,
        diagnostics: any NutritionPipelineV2DiagnosticLogging = NutritionPipelineV2SystemDiagnostics()
    ) {
        resolver = pipeline
        self.diagnostics = diagnostics
    }

    var total: NutritionFacts {
        candidates.reduce(.zero) { partial, candidate in
            guard let resolution = resolutions[candidate.id], resolution.state == .resolved else {
                return partial
            }
            return partial.adding(resolution.nutrition)
        }
    }

    var foodReviewCount: Int { candidates.filter(\.needsFoodReview).count }
    var portionReviewCount: Int { candidates.filter(\.needsPortionReview).count }
    var selectionRequiredCount: Int {
        resolutions.values.filter { $0.state == .needsSelection }.count
    }
    var unresolvedCount: Int {
        resolutions.values.filter { $0.state != .resolved && $0.state != .needsSelection }.count
    }
    var resolvingCount: Int {
        resolutions.values.filter { $0.state == .resolving }.count
    }
    var hasActiveResolutionTask: Bool { resolutionTaskHandle != nil }

    func resolve(candidates: [FoodCandidate]) async {
        start(candidates: candidates)
        await waitForCurrentResolution()
    }

    func start(candidates: [FoodCandidate]) {
        resolutionTaskHandle?.task.cancel()
        generation = NutritionResolutionGeneration()
        run = NutritionResolutionRunID()
        var seen = Set<UUID>()
        let uniqueCandidates = candidates.filter { seen.insert($0.id).inserted }
        self.candidates = uniqueCandidates
        revisions = Dictionary(uniqueKeysWithValues: uniqueCandidates.map { ($0.id, 0) })
        resolutions = Dictionary(uniqueKeysWithValues: uniqueCandidates.map { candidate in
            let request = makeRequest(candidate, generationID: generation.id, runID: run.id)
            return (candidate.id, CandidateNutritionResolution.unresolved(request))
        })
        startCurrentGeneration()
    }

    func restartCurrentGeneration() {
        run = NutritionResolutionRunID()
        startCurrentGeneration()
    }

    func editCandidate(_ updated: FoodCandidate) {
        guard let index = candidates.firstIndex(where: { $0.id == updated.id }) else { return }
        revisions[updated.id, default: 0] += 1
        candidates[index] = updated
        let request = makeRequest(updated, generationID: generation.id, runID: run.id)
        resolutions[updated.id] = .unresolved(request)
    }

    func cancelAndWait() async {
        guard let captured = resolutionTaskHandle else { return }
        let capturedHandles = Array(resolutionTaskHandles.values)
        for handle in capturedHandles { handle.task.cancel() }
        for handle in capturedHandles {
            await resolver.cancelInFlight(
                generationID: handle.generationID,
                runID: handle.runID
            )
        }
        for handle in capturedHandles { await handle.task.value }
        guard generation.id == captured.generationID, run.id == captured.runID else { return }
        finalizeNonFinalCandidates(
            generationID: captured.generationID,
            runID: captured.runID,
            kind: .cancelled,
            code: "cancelled",
            state: .cancelled
        )
        if resolutionTaskHandle?.token == captured.token {
            resolutionTaskHandle = nil
        }
    }

    func waitForCurrentResolution() async {
        let captured = resolutionTaskHandle
        await captured?.task.value
    }

    func revision(for candidateID: UUID) -> Int? {
        revisions[candidateID]
    }

    private func startCurrentGeneration() {
        let generationID = generation.id
        let runID = run.id
        let candidateSnapshot = candidates
        let revisionSnapshot = revisions
        for candidate in candidateSnapshot {
            let request = makeRequest(candidate, generationID: generationID, runID: runID)
            resolutions[candidate.id] = CandidateNutritionResolution(request: request, state: .resolving)
        }
        let taskToken = UUID()
        let task = Task { [weak self, resolver] in
            let output = await resolver.resolve(
                candidates: candidateSnapshot,
                generationID: generationID,
                runID: runID,
                revisions: revisionSnapshot
            )
            guard let self else { return }
            apply(
                output,
                generationID: generationID,
                runID: runID,
                taskToken: taskToken,
                candidateSnapshot: candidateSnapshot,
                revisions: revisionSnapshot
            )
            taskCompleted(taskToken)
        }
        let handle = ResolutionTaskHandle(
            token: taskToken,
            generationID: generationID,
            runID: runID,
            task: task
        )
        resolutionTaskHandle = handle
        resolutionTaskHandles[taskToken] = handle
    }

    private func apply(
        _ output: [CandidateNutritionResolution],
        generationID: UUID,
        runID: UUID,
        taskToken: UUID,
        candidateSnapshot: [FoodCandidate],
        revisions expectedRevisions: [UUID: Int]
    ) {
        guard generation.id == generationID,
              run.id == runID,
              resolutionTaskHandle?.token == taskToken else {
            return
        }
        let expectedIDs = Set(candidateSnapshot.map(\.id))
        var currentResults: [UUID: [CandidateNutritionResolution]] = [:]
        for resolution in output {
            guard expectedIDs.contains(resolution.candidateID) else {
                diagnostics.record(.unknownCandidateResult)
                continue
            }
            guard resolution.generationID == generationID, resolution.runID == runID else {
                diagnostics.record(.invalidFinalState)
                continue
            }
            guard resolution.revision == expectedRevisions[resolution.candidateID],
                  resolution.revision == revisions[resolution.candidateID] else {
                diagnostics.record(.staleRevisionResult)
                continue
            }
            currentResults[resolution.candidateID, default: []].append(resolution)
        }

        for candidate in candidates where expectedIDs.contains(candidate.id) {
            let values = currentResults[candidate.id, default: []]
            switch values.count {
            case 0:
                diagnostics.record(.missingCandidateResult)
                resolutions[candidate.id] = failureResolution(
                    candidate,
                    generationID: generationID,
                    runID: runID,
                    kind: .missingFinalState,
                    code: "missing_final_state"
                )
            case 1 where values[0].state.isFinal:
                resolutions[candidate.id] = values[0]
            case 1:
                diagnostics.record(.invalidFinalState)
                resolutions[candidate.id] = failureResolution(
                    candidate,
                    generationID: generationID,
                    runID: runID,
                    kind: .invalidFinalState,
                    code: "invalid_final_state"
                )
            default:
                diagnostics.record(.duplicateCandidateResult)
                resolutions[candidate.id] = failureResolution(
                    candidate,
                    generationID: generationID,
                    runID: runID,
                    kind: .duplicateCandidateResult,
                    code: "duplicate_candidate_result"
                )
            }
        }
        finalizeNonFinalCandidates(
            generationID: generationID,
            runID: runID,
            kind: .invalidFinalState,
            code: "invalid_final_state"
        )
        assert(resolvingCount == 0)
    }

    private func taskCompleted(_ token: UUID) {
        resolutionTaskHandles.removeValue(forKey: token)
        if resolutionTaskHandle?.token == token {
            assert(resolvingCount == 0)
            resolutionTaskHandle = nil
        }
    }

    private func finalizeNonFinalCandidates(
        generationID: UUID,
        runID: UUID,
        kind: NutritionResolutionFailureKind,
        code: String,
        state: NutritionV2ResolutionState = .failed
    ) {
        for candidate in candidates where resolutions[candidate.id]?.state.isFinal != true {
            diagnostics.record(.invalidFinalState)
            resolutions[candidate.id] = failureResolution(
                candidate,
                generationID: generationID,
                runID: runID,
                kind: kind,
                code: code,
                state: state
            )
        }
    }

    private func failureResolution(
        _ candidate: FoodCandidate,
        generationID: UUID,
        runID: UUID,
        kind: NutritionResolutionFailureKind,
        code: String,
        state: NutritionV2ResolutionState = .failed
    ) -> CandidateNutritionResolution {
        CandidateNutritionResolution(
            request: makeRequest(candidate, generationID: generationID, runID: runID),
            state: state,
            failure: NutritionResolutionFailure(kind: kind, code: code)
        )
    }

    private func makeRequest(
        _ candidate: FoodCandidate,
        generationID: UUID,
        runID: UUID
    ) -> NutritionResolutionRequest {
        NutritionResolutionRequest(
            candidate: candidate,
            generationID: generationID,
            runID: runID,
            revision: revisions[candidate.id, default: 0]
        )
    }
}
