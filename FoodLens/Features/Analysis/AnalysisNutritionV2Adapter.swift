import Foundation

@MainActor
final class AnalysisNutritionV2Adapter {
    struct EditSnapshot {
        let candidate: FoodCandidate
        let searchRevision: Int
        let portionRevision: Int
        let resolution: CandidateNutritionResolution?
        let wasResolving: Bool
        let attemptID: UUID?
    }

    struct CandidateAttempt: Equatable {
        let id: UUID
        let generationID: UUID
        let runID: UUID
        let searchRevision: Int
        let ownerToken: UUID
    }

    struct TaskHandle {
        enum Kind { case initialBatch, candidate(UUID) }

        let token: UUID
        let generationID: UUID
        let runID: UUID
        let kind: Kind
        let attempts: [UUID: CandidateAttempt]
        let task: Task<Void, Never>
    }

    let pipeline: NutritionPipelineV2
    var generationID = UUID()
    var generationRunID = UUID()
    var searchRevisions: [UUID: Int] = [:]
    var portionRevisions: [UUID: Int] = [:]
    var resolutions: [UUID: CandidateNutritionResolution] = [:]
    var candidates: [UUID: FoodCandidate] = [:]
    var editSnapshots: [UUID: EditSnapshot] = [:]
    var candidateAttemptIDs: [UUID: UUID] = [:]
    var onChange: (() -> Void)?

    var initialBatchHandle: TaskHandle?
    var candidateHandles: [UUID: TaskHandle] = [:]
    var activeAttempts: [UUID: CandidateAttempt] = [:]

    init(pipeline: NutritionPipelineV2) {
        self.pipeline = pipeline
    }

    var runID: UUID { generationRunID }
    var revisions: [UUID: Int] { searchRevisions }
    var resolvingCount: Int { resolutions.values.filter { $0.state == .resolving }.count }
    var unresolvedCount: Int { resolutions.values.filter { $0.state != .resolved }.count }
    var hasActiveTask: Bool { initialBatchHandle != nil || !candidateHandles.isEmpty }

    var total: NutritionFacts {
        resolutions.values.reduce(.zero) { partial, resolution in
            resolution.state == .resolved ? partial.adding(resolution.nutrition) : partial
        }
    }

    func startNewGeneration(candidates newCandidates: [FoodCandidate]) {
        invalidateGenerationHandles()
        generationID = UUID()
        generationRunID = UUID()
        var seen = Set<UUID>()
        let unique = newCandidates.filter { seen.insert($0.id).inserted }
        candidates = Dictionary(uniqueKeysWithValues: unique.map { ($0.id, $0) })
        searchRevisions = Dictionary(uniqueKeysWithValues: unique.map { ($0.id, 0) })
        portionRevisions = Dictionary(uniqueKeysWithValues: unique.map { ($0.id, 0) })
        resolutions.removeAll(keepingCapacity: true)
        editSnapshots.removeAll(keepingCapacity: true)
        candidateAttemptIDs.removeAll(keepingCapacity: true)
        activeAttempts.removeAll(keepingCapacity: true)

        let batchToken = UUID()
        var remoteCandidates: [FoodCandidate] = []
        var attempts: [UUID: CandidateAttempt] = [:]
        for candidate in unique {
            let attempt = CandidateAttempt(
                id: UUID(), generationID: generationID, runID: generationRunID,
                searchRevision: 0, ownerToken: batchToken
            )
            candidateAttemptIDs[candidate.id] = attempt.id
            let request = request(for: candidate, runID: generationRunID)
            if let local = pipeline.localPreflight(request) {
                resolutions[candidate.id] = local
            } else {
                remoteCandidates.append(candidate)
                attempts[candidate.id] = attempt
                activeAttempts[candidate.id] = attempt
                resolutions[candidate.id] = CandidateNutritionResolution(
                    request: request, state: .resolving
                )
            }
        }
        if remoteCandidates.isEmpty {
            notifyAndAssert()
            logBatchCompletion()
        } else {
            launchInitialBatch(remoteCandidates, token: batchToken, attempts: attempts)
            notifyAndAssert()
        }
    }

    func resolveCandidate(_ candidate: FoodCandidate) {
        guard candidates[candidate.id] != nil else { return }
        candidates[candidate.id] = candidate
        searchRevisions[candidate.id, default: 0] += 1
        beginCandidateResolution(candidate)
    }

    func cancelAndWait(expectedGenerationID: UUID? = nil) async {
        if let expectedGenerationID, generationID != expectedGenerationID { return }
        let capturedGeneration = generationID
        let capturedBatch = initialBatchHandle
        let capturedCandidates = Array(candidateHandles.values)
        let captured = [capturedBatch].compactMap { $0 } + capturedCandidates
        guard !captured.isEmpty else { return }
        for handle in captured { handle.task.cancel() }
        for handle in captured {
            await pipeline.cancelInFlight(generationID: handle.generationID, runID: handle.runID)
        }
        for handle in captured { await handle.task.value }
        guard generationID == capturedGeneration else { return }
        for (candidateID, attempt) in activeAttempts
        where attempt.generationID == capturedGeneration {
            guard let candidate = candidates[candidateID] else { continue }
            resolutions[candidateID] = failure(
                candidate, runID: attempt.runID, kind: .cancelled,
                code: "cancelled", state: .cancelled
            )
        }
        activeAttempts = activeAttempts.filter { $0.value.generationID != capturedGeneration }
        if initialBatchHandle?.token == capturedBatch?.token { initialBatchHandle = nil }
        for handle in capturedCandidates {
            guard let candidateID = handle.candidateID,
                  candidateHandles[candidateID]?.token == handle.token else { continue }
            candidateHandles.removeValue(forKey: candidateID)
        }
        notifyAndAssert()
    }

    func waitForCurrentResolution() async {
        while true {
            let handles = activeTaskHandles()
            guard !handles.isEmpty else { return }
            for handle in handles { await handle.task.value }
        }
    }

    func resolution(for candidateID: UUID) -> CandidateNutritionResolution? {
        resolutions[candidateID]
    }

    func revision(for candidateID: UUID) -> Int? { searchRevisions[candidateID] }
    func portionRevision(for candidateID: UUID) -> Int? { portionRevisions[candidateID] }
    func hasActiveAttempt(candidateID: UUID) -> Bool { activeAttempts[candidateID] != nil }

    func registrySnapshot() async -> NutritionInFlightRegistry.Snapshot {
        await pipeline.inFlightSnapshot()
    }

    func tombstoneSnapshot() async -> NutritionOrphanTaskTracker.Snapshot {
        await pipeline.tombstoneSnapshot()
    }

    func beginCandidateResolution(_ candidate: FoodCandidate) {
        invalidateCandidateAttempt(candidateID: candidate.id)
        let token = UUID()
        let operationRun = UUID()
        let attempt = CandidateAttempt(
            id: UUID(), generationID: generationID, runID: operationRun,
            searchRevision: searchRevisions[candidate.id, default: 0], ownerToken: token
        )
        candidateAttemptIDs[candidate.id] = attempt.id
        let request = request(for: candidate, runID: operationRun)
        if let local = pipeline.localPreflight(request) {
            resolutions[candidate.id] = local
            notifyAndAssert()
            logResolutionFinal(local, startedAt: Date())
            logBatchCompletion()
            return
        }
        activeAttempts[candidate.id] = attempt
        resolutions[candidate.id] = CandidateNutritionResolution(request: request, state: .resolving)
        launchCandidate(candidate, token: token, attempt: attempt)
        notifyAndAssert()
    }

    private func launchInitialBatch(
        _ snapshot: [FoodCandidate],
        token: UUID,
        attempts: [UUID: CandidateAttempt]
    ) {
        let handle = makeHandle(
            snapshot: snapshot, token: token, runID: generationRunID,
            kind: .initialBatch, attempts: attempts
        )
        initialBatchHandle = handle
    }

    private func launchCandidate(
        _ candidate: FoodCandidate,
        token: UUID,
        attempt: CandidateAttempt
    ) {
        let handle = makeHandle(
            snapshot: [candidate], token: token, runID: attempt.runID,
            kind: .candidate(candidate.id), attempts: [candidate.id: attempt]
        )
        candidateHandles[candidate.id] = handle
    }

    private func makeHandle(
        snapshot: [FoodCandidate],
        token: UUID,
        runID: UUID,
        kind: TaskHandle.Kind,
        attempts: [UUID: CandidateAttempt]
    ) -> TaskHandle {
        let operationGeneration = generationID
        let operationRevisions = Dictionary(uniqueKeysWithValues: attempts.map {
            ($0.key, $0.value.searchRevision)
        })
        let startedAt = Date()
        logResolutionStart(candidates: snapshot, startedAt: startedAt)
        let task = Task { [weak self, pipeline] in
            let output = await pipeline.resolve(
                candidates: snapshot, generationID: operationGeneration,
                runID: runID, revisions: operationRevisions
            )
            guard let self else { return }
            apply(
                output, generationID: operationGeneration, runID: runID,
                token: token, attempts: attempts, startedAt: startedAt
            )
            taskCompleted(token: token, kind: kind, attempts: attempts)
        }
        return TaskHandle(
            token: token, generationID: operationGeneration, runID: runID,
            kind: kind, attempts: attempts, task: task
        )
    }
}

@MainActor
extension AnalysisNutritionV2Adapter {
    func apply(
        _ output: [CandidateNutritionResolution],
        generationID expectedGeneration: UUID,
        runID expectedRun: UUID,
        token: UUID,
        attempts: [UUID: CandidateAttempt],
        startedAt: Date
    ) {
        guard generationID == expectedGeneration else { return }
        var grouped: [UUID: [CandidateNutritionResolution]] = [:]
        for value in output where attempts[value.candidateID] != nil {
            grouped[value.candidateID, default: []].append(value)
        }
        for (candidateID, expectedAttempt) in attempts {
            guard candidates[candidateID] != nil,
                  activeAttempts[candidateID] == expectedAttempt,
                  candidateAttemptIDs[candidateID] == expectedAttempt.id,
                  searchRevisions[candidateID] == expectedAttempt.searchRevision else {
                continue
            }
            let values = grouped[candidateID, default: []].filter {
                $0.generationID == expectedGeneration
                    && $0.runID == expectedRun
                    && $0.revision == expectedAttempt.searchRevision
            }
            guard let candidate = candidates[candidateID] else { continue }
            if values.count == 1, values[0].state.isFinal {
                let final = resolutionForLatestPortion(
                    values[0], candidate: candidate, runID: expectedRun
                )
                resolutions[candidateID] = final
                logResolutionFinal(final, startedAt: startedAt)
            } else {
                resolutions[candidateID] = failure(
                    candidate, runID: expectedRun,
                    kind: values.count > 1 ? .duplicateCandidateResult : .missingFinalState,
                    code: values.count > 1 ? "duplicate_candidate_result" : "missing_final_state"
                )
            }
            activeAttempts.removeValue(forKey: candidateID)
        }
        notifyAndAssert()
    }

    func taskCompleted(
        token: UUID,
        kind: TaskHandle.Kind,
        attempts: [UUID: CandidateAttempt]
    ) {
        guard generationID == attempts.values.first?.generationID else { return }
        for (candidateID, expectedAttempt) in attempts
        where activeAttempts[candidateID] == expectedAttempt {
            if let candidate = candidates[candidateID] {
                resolutions[candidateID] = failure(
                    candidate, runID: expectedAttempt.runID,
                    kind: .missingFinalState, code: "missing_final_state"
                )
            }
            activeAttempts.removeValue(forKey: candidateID)
        }
        switch kind {
        case .initialBatch:
            if initialBatchHandle?.token == token { initialBatchHandle = nil }
        case .candidate(let candidateID):
            if candidateHandles[candidateID]?.token == token {
                candidateHandles.removeValue(forKey: candidateID)
            }
        }
        logBatchCompletion()
        notifyAndAssert()
    }

    func request(for candidate: FoodCandidate, runID: UUID? = nil) -> NutritionResolutionRequest {
        NutritionResolutionRequest(
            candidate: candidate, generationID: generationID,
            runID: runID ?? generationRunID,
            revision: searchRevisions[candidate.id, default: 0]
        )
    }

    func failure(
        _ candidate: FoodCandidate,
        runID: UUID,
        kind: NutritionResolutionFailureKind,
        code: String,
        state: NutritionV2ResolutionState = .failed
    ) -> CandidateNutritionResolution {
        CandidateNutritionResolution(
            request: request(for: candidate, runID: runID), state: state,
            failure: NutritionResolutionFailure(kind: kind, code: code)
        )
    }

    func resolutionForLatestPortion(
        _ resolution: CandidateNutritionResolution,
        candidate: FoodCandidate,
        runID: UUID
    ) -> CandidateNutritionResolution {
        guard resolution.state == .resolved, let metadata = resolution.sourceMetadata else {
            return rebased(
                resolution, candidate: candidate, runID: runID,
                revision: searchRevisions[candidate.id, default: 0]
            )
        }
        return recalculated(resolution, candidate: candidate, metadata: metadata, runID: runID)
    }

    func recalculated(
        _ resolution: CandidateNutritionResolution,
        candidate: FoodCandidate,
        metadata: NutritionV2SourceMetadata,
        runID: UUID
    ) -> CandidateNutritionResolution {
        let request = request(for: candidate, runID: runID)
        do {
            let calculated = try NutritionCalculator().calculate(
                candidate: match(from: metadata), portion: candidate.portion
            )
            return CandidateNutritionResolution(
                request: request, state: .resolved, calculatedNutrition: calculated,
                sourceMetadata: metadata, candidates: resolution.candidates,
                missingModifiers: resolution.missingModifiers
            )
        } catch NutritionScalingError.unitMismatch {
            return CandidateNutritionResolution(
                request: request, state: .unitMismatch, candidates: resolution.candidates
            )
        } catch {
            return failure(
                candidate, runID: runID, kind: .invalidInput, code: "invalid_portion"
            )
        }
    }

    func rebased(
        _ resolution: CandidateNutritionResolution,
        candidate: FoodCandidate,
        runID: UUID,
        revision: Int
    ) -> CandidateNutritionResolution {
        let request = NutritionResolutionRequest(
            candidate: candidate, generationID: generationID,
            runID: runID, revision: revision
        )
        return CandidateNutritionResolution(
            request: request, state: resolution.state,
            calculatedNutrition: resolution.calculatedNutrition,
            sourceMetadata: resolution.sourceMetadata, candidates: resolution.candidates,
            missingModifiers: resolution.missingModifiers, failure: resolution.failure
        )
    }

    func sourceMetadata(
        match: NutritionMatchCandidate,
        method: NutritionV2ResolutionMethod,
        matchedQuery: String
    ) -> NutritionV2SourceMetadata {
        NutritionV2SourceMetadata(
            sourceKind: match.sourceCode == "seed" ? .seed : .mfds,
            sourceID: match.id, officialFoodName: match.foodName,
            sourceDisplayName: match.sourceName, basis: match.basis,
            basisNutrition: match.nutritionPerBasis, matchedQuery: matchedQuery,
            canonicalID: nil, resolutionMethod: method, resolvedAt: Date(),
            dataVersion: match.dataDate.isEmpty ? "mfds-live" : match.dataDate
        )
    }

    func match(from metadata: NutritionV2SourceMetadata) -> NutritionMatchCandidate {
        NutritionMatchCandidate(
            id: metadata.sourceID, foodName: metadata.officialFoodName,
            representativeName: metadata.officialFoodName, category: "",
            dataGroup: metadata.sourceKind.rawValue, dataClass: "snapshot", makerName: "",
            sourceName: metadata.sourceDisplayName, sourceCode: metadata.sourceKind.rawValue,
            basis: metadata.basis, nutritionPerBasis: metadata.basisNutrition,
            servingReference: "", foodWeight: "", dataDate: metadata.dataVersion,
            score: 0, reasons: []
        )
    }

    func activeTaskHandles(includeUnowned: Bool = false) -> [TaskHandle] {
        var values = Array(candidateHandles.values)
        if let batch = initialBatchHandle,
           includeUnowned || activeAttempts.values.contains(where: { $0.ownerToken == batch.token }) {
            values.append(batch)
        }
        return values
    }

    func notifyAndAssert() {
#if DEBUG
        let resolvingIDs = Set(resolutions.compactMap { $0.value.state == .resolving ? $0.key : nil })
        let ownerTokens = Set(candidateHandles.values.map(\.token) + [initialBatchHandle?.token].compactMap { $0 })
        assert(resolvingIDs == Set(activeAttempts.keys), "resolving candidates must own active attempts")
        assert(activeAttempts.allSatisfy { candidates[$0.key] != nil })
        assert(activeAttempts.values.allSatisfy { ownerTokens.contains($0.ownerToken) })
        assert(Set(candidates.keys).count == candidates.count)
#endif
        notify()
    }

    func notify() { onChange?() }
}

private extension AnalysisNutritionV2Adapter.TaskHandle {
    var candidateID: UUID? {
        guard case .candidate(let id) = kind else { return nil }
        return id
    }
}
