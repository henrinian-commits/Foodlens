import Foundation

@MainActor
final class NutritionPipelineV2Coordinator {
    private let pipeline: NutritionPipelineV2
    private(set) var generation = NutritionResolutionGeneration()
    private(set) var candidates: [FoodCandidate] = []
    private(set) var resolutions: [UUID: CandidateNutritionResolution] = [:]
    private var revisions: [UUID: Int] = [:]
    private var resolutionTask: Task<Void, Never>?

    init(pipeline: NutritionPipelineV2) {
        self.pipeline = pipeline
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

    func resolve(candidates: [FoodCandidate]) async {
        start(candidates: candidates)
        await waitForCurrentResolution()
    }

    func start(candidates: [FoodCandidate]) {
        resolutionTask?.cancel()
        generation = NutritionResolutionGeneration()
        var seen = Set<UUID>()
        let uniqueCandidates = candidates.filter { seen.insert($0.id).inserted }
        self.candidates = uniqueCandidates
        revisions = Dictionary(uniqueKeysWithValues: uniqueCandidates.map { ($0.id, 0) })
        resolutions = Dictionary(uniqueKeysWithValues: uniqueCandidates.map { candidate in
            let request = NutritionResolutionRequest(
                candidate: candidate,
                generationID: generation.id,
                revision: 0
            )
            return (candidate.id, CandidateNutritionResolution.unresolved(request))
        })
        startCurrentGeneration()
    }

    func restartCurrentGeneration() {
        resolutionTask?.cancel()
        startCurrentGeneration()
    }

    func editCandidate(_ updated: FoodCandidate) {
        guard let index = candidates.firstIndex(where: { $0.id == updated.id }) else { return }
        revisions[updated.id, default: 0] += 1
        candidates[index] = updated
        let request = NutritionResolutionRequest(
            candidate: updated,
            generationID: generation.id,
            revision: revisions[updated.id, default: 0]
        )
        resolutions[updated.id] = .unresolved(request)
    }

    func cancelAndWait() async {
        resolutionTask?.cancel()
        await waitForCurrentResolution()
    }

    func waitForCurrentResolution() async {
        let task = resolutionTask
        await task?.value
    }

    func revision(for candidateID: UUID) -> Int? {
        revisions[candidateID]
    }

    private func startCurrentGeneration() {
        let currentGeneration = generation.id
        let candidateSnapshot = candidates
        let revisionSnapshot = revisions
        for candidate in candidateSnapshot {
            let request = NutritionResolutionRequest(
                candidate: candidate,
                generationID: currentGeneration,
                revision: revisionSnapshot[candidate.id, default: 0]
            )
            resolutions[candidate.id] = CandidateNutritionResolution(
                request: request,
                state: .resolving
            )
        }
        resolutionTask = Task { [weak self, pipeline] in
            let output = await pipeline.resolve(
                candidates: candidateSnapshot,
                generationID: currentGeneration,
                revisions: revisionSnapshot
            )
            guard let self else { return }
            apply(
                output,
                generationID: currentGeneration,
                revisions: revisionSnapshot
            )
        }
    }

    private func apply(
        _ output: [CandidateNutritionResolution],
        generationID: UUID,
        revisions expectedRevisions: [UUID: Int]
    ) {
        guard generation.id == generationID else { return }
        for resolution in output {
            guard resolution.generationID == generationID,
                  resolution.revision == expectedRevisions[resolution.candidateID],
                  resolution.revision == revisions[resolution.candidateID],
                  candidates.contains(where: { $0.id == resolution.candidateID }) else {
                continue
            }
            resolutions[resolution.candidateID] = resolution
        }
        resolutionTask = nil
    }
}
