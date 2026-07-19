import Foundation
import OSLog

@MainActor
extension AnalysisNutritionV2Adapter {
    func logResolutionStart(candidates: [FoodCandidate], startedAt: Date) {
#if DEBUG
        for candidate in candidates {
            log(
                phase: "resolve_start",
                candidateID: candidate.id,
                revision: revisions[candidate.id, default: 0],
                detail: "elapsed_ms=0"
            )
        }
#endif
    }

    func logResolutionFinal(
        _ resolution: CandidateNutritionResolution,
        startedAt: Date
    ) {
#if DEBUG
        let elapsed = max(Int(Date().timeIntervalSince(startedAt) * 1_000), 0)
        let source = resolution.sourceMetadata?.resolutionMethod == .automaticLocal
            ? "local_hit" : "local_miss"
        log(
            phase: "resolve_end",
            candidateID: resolution.candidateID,
            revision: resolution.revision,
            detail: "\(source) final=\(resolution.state.rawValue) elapsed_ms=\(elapsed)"
        )
#endif
    }

    func logBatchCompletion() {
#if DEBUG
        let resolving = resolvingCount
        Task { [weak self] in
            guard let self else { return }
            let registry = await registrySnapshot()
            let tombstone = await tombstoneSnapshot()
            log(
                phase: "batch_end",
                candidateID: nil,
                revision: nil,
                detail: "resolving=\(resolving) entries=\(registry.entries) pending=\(registry.pendingKeys) tombstones=\(tombstone.tombstoneTasks)"
            )
        }
#endif
    }

    private func log(
        phase: String,
        candidateID: UUID?,
        revision: Int?,
        detail: String
    ) {
#if DEBUG
        let generation = String(generationID.uuidString.prefix(8))
        let run = String(runID.uuidString.prefix(8))
        let candidate = candidateID.map { String($0.uuidString.prefix(8)) } ?? "batch"
        NutritionV2ProductionLog.logger.info(
            "\(phase, privacy: .public) generation=\(generation, privacy: .public) run=\(run, privacy: .public) candidate=\(candidate, privacy: .public) revision=\(revision ?? -1) \(detail, privacy: .public)"
        )
#endif
    }
}

private enum NutritionV2ProductionLog {
    static let logger = Logger(
        subsystem: "com.test.FoodLens",
        category: "NutritionPipelineV2Production"
    )
}
