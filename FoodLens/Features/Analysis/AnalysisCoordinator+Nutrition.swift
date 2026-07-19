import Foundation
import OSLog

@MainActor
extension AnalysisCoordinator {
    var nutritionGenerationID: UUID { nutritionV2.generationID }
    var nutritionRunID: UUID { nutritionV2.runID }
    var nutritionResolvingCount: Int { nutritionV2.resolvingCount }
    var nutritionUnresolvedCount: Int { nutritionV2.unresolvedCount }

    func startNutritionResolution() {
        nutritionV2.startNewGeneration(candidates: candidates)
    }

    func searchNutrition(candidateID: UUID, searchTerm: String? = nil) {
        nutritionV2.retry(candidateID: candidateID, searchTerm: searchTerm)
    }

    func searchNutritionUsingCoreFood(candidateID: UUID) {
        nutritionV2.retryUsingCoreFood(candidateID: candidateID)
    }

    @discardableResult
    func selectNutrition(candidateID: UUID, match: NutritionMatchCandidate) -> Bool {
        let selected = nutritionV2.select(candidateID: candidateID, match: match)
        if selected, let index = candidates.firstIndex(where: { $0.id == candidateID }) {
            candidates[index].isUserEdited = true
        }
        return selected
    }

    func beginNutritionEditing(candidateID: UUID) {
        nutritionV2.beginEditing(candidateID: candidateID)
    }

    func restoreCandidate(_ candidate: FoodCandidate) {
        nutritionV2.restoreEditedCandidate(candidateID: candidate.id)
    }

    func waitForNutritionResolution() async {
        await nutritionV2.waitForCurrentResolution()
    }

    func cancelNutritionResolution(generationID: UUID? = nil) async {
        await nutritionV2.cancelAndWait(expectedGenerationID: generationID)
    }

    func nutritionResolution(
        candidateID: UUID
    ) -> CandidateNutritionResolution? {
        nutritionV2.resolution(for: candidateID)
    }

    func nutritionRevision(candidateID: UUID) -> Int? {
        nutritionV2.revision(for: candidateID)
    }

    func nutritionPortionRevision(candidateID: UUID) -> Int? {
        nutritionV2.portionRevision(for: candidateID)
    }

    func hasActiveNutritionAttempt(candidateID: UUID) -> Bool {
        nutritionV2.hasActiveAttempt(candidateID: candidateID)
    }

    func nutritionMissingModifiers(candidateID: UUID) -> [String] {
        Array(nutritionV2.resolution(for: candidateID)?.missingModifiers ?? []).sorted()
    }

    func nutritionRegistrySnapshot() async -> NutritionInFlightRegistry.Snapshot {
        await nutritionV2.registrySnapshot()
    }

    func nutritionTombstoneSnapshot() async -> NutritionOrphanTaskTracker.Snapshot {
        await nutritionV2.tombstoneSnapshot()
    }

    func applyNutritionV2Projection() {
        for index in candidates.indices {
            let candidateID = candidates[index].id
            guard let source = nutritionV2.candidates[candidateID],
                  let resolution = nutritionV2.resolution(for: candidateID) else { continue }
            let foodReviewState = candidates[index].foodReviewState
            let portionReviewState = candidates[index].portionReviewState
            candidates[index] = source
            candidates[index].foodReviewState = foodReviewState
            candidates[index].portionReviewState = portionReviewState
            apply(resolution: resolution, at: index)
        }
        refreshReadyState()
        logNutritionV2Snapshot()
    }

    func refreshReadyState() {
        guard state == .ready || state == .partial else { return }
        let recognitionNeedsReview = candidates.contains {
            $0.needsFoodReview || $0.needsPortionReview
        }
        state = warnings.isEmpty && !recognitionNeedsReview ? .ready : .partial
    }

    private func apply(
        resolution: CandidateNutritionResolution,
        at index: Int
    ) {
        candidates[index].nutrition = resolution.nutrition
        candidates[index].nutritionMatches = Array(resolution.candidates.prefix(5))
        candidates[index].nutritionErrorMessage = failureMessage(resolution.failure)
        if let metadata = resolution.sourceMetadata {
            candidates[index].nutritionSource = metadata.sourceKind
            candidates[index].nutritionMetadata = NutritionSourceMetadata(
                referenceID: metadata.sourceID,
                sourceName: metadata.sourceDisplayName,
                foodName: metadata.officialFoodName,
                basis: metadata.basis,
                selectionKind: selectionKind(metadata.resolutionMethod)
            )
        } else {
            candidates[index].nutritionMetadata = nil
        }
        candidates[index].nutritionState = presentationState(resolution)
    }

    private func presentationState(
        _ resolution: CandidateNutritionResolution
    ) -> NutritionResolutionState {
        switch resolution.state {
        case .unresolved: .idle
        case .resolving: .searching
        case .resolved:
            switch resolution.sourceMetadata?.resolutionMethod {
            case .userSelected: .selectedMatch
            case .manual: .manual
            default: .automaticMatch
            }
        case .needsSelection: .needsSelection
        case .notFound: .notFound
        case .unitMismatch: .unitMismatch
        case .cancelled: .cancelled
        case .failed:
            switch resolution.failure?.kind {
            case .configuration: .configurationError
            case .candidateTimeout, .batchTimeout: .timeout
            case .resourceUnavailable: .resourceUnavailable
            case .cancelled: .cancelled
            default: .networkError
            }
        }
    }

    private func failureMessage(_ failure: NutritionResolutionFailure?) -> String? {
        switch failure?.kind {
        case .candidateTimeout, .batchTimeout:
            "영양정보 검색 시간이 초과됐어요. 다시 검색하거나 직접 입력해 주세요."
        case .configuration:
            "식약처 검색 설정을 사용할 수 없어요. 직접 입력할 수 있어요."
        case .resourceUnavailable:
            "검색 작업이 많아요. 잠시 후 다시 검색하거나 직접 입력해 주세요."
        case .decoding:
            "영양정보 응답을 확인하지 못했어요. 다시 검색해 주세요."
        case .network:
            "영양정보 서버에 연결하지 못했어요. 다시 검색해 주세요."
        case .cancelled:
            "영양정보 검색을 취소했어요. 다시 검색할 수 있어요."
        case .invalidInput:
            "중량과 영양정보 값을 확인해 주세요."
        case .missingFinalState, .duplicateCandidateResult, .invalidFinalState, .unknown:
            "영양정보를 확정하지 못했어요. 다시 검색하거나 직접 입력해 주세요."
        case .none:
            nil
        }
    }

    private func selectionKind(
        _ method: NutritionV2ResolutionMethod
    ) -> NutritionSelectionKind {
        switch method {
        case .automaticLocal, .automaticRemote: .automatic
        case .userSelected: .user
        case .manual: .manual
        }
    }

    private func logNutritionV2Snapshot() {
#if DEBUG
        let generation = String(nutritionV2.generationID.uuidString.prefix(8))
        let run = String(nutritionV2.runID.uuidString.prefix(8))
        let resolving = nutritionV2.resolvingCount
        NutritionProductionLogger.logger.info(
            "batch generation=\(generation, privacy: .public) run=\(run, privacy: .public) resolving=\(resolving)"
        )
        Task { [nutritionV2] in
            let registry = await nutritionV2.registrySnapshot()
            let tombstone = await nutritionV2.tombstoneSnapshot()
            NutritionProductionLogger.logger.info(
                "resources entries=\(registry.entries) pending=\(registry.pendingKeys) waiters=\(registry.waiters) tombstones=\(tombstone.tombstoneTasks)"
            )
        }
#endif
    }
}

private enum NutritionProductionLogger {
    static let logger = Logger(
        subsystem: "com.test.FoodLens",
        category: "NutritionPipelineV2Production"
    )
}
