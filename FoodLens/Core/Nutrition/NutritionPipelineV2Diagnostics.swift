import OSLog

enum NutritionPipelineV2DiagnosticCode: String, Equatable, Sendable {
    case missingCandidateResult = "missing_candidate_result"
    case unknownCandidateResult = "unknown_candidate_result"
    case duplicateCandidateResult = "duplicate_candidate_result"
    case staleRevisionResult = "stale_revision_result"
    case invalidFinalState = "invalid_final_state"
}

protocol NutritionPipelineV2DiagnosticLogging: Sendable {
    func record(_ code: NutritionPipelineV2DiagnosticCode)
}

struct NutritionPipelineV2SystemDiagnostics: NutritionPipelineV2DiagnosticLogging {
    private let logger = Logger(
        subsystem: "com.test.FoodLens",
        category: "NutritionPipelineV2"
    )

    func record(_ code: NutritionPipelineV2DiagnosticCode) {
#if DEBUG
        logger.debug("code=\(code.rawValue, privacy: .public)")
#endif
    }
}
