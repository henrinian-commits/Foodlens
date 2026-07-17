import Foundation
import OSLog

enum NutritionResolutionLogSource: String, Equatable, Sendable {
    case seed
    case mfds
    case ui
}

struct NutritionResolutionLogEvent: Equatable, Sendable {
    let candidateID: String
    let originalName: String
    let normalizedName: String
    let source: NutritionResolutionLogSource
    let candidateCount: Int
    let topCandidates: [String]
    let autoSelect: Bool
    let autoSelectReason: String
    let nutritionResolution: String
    let uiUpdateState: String
}

protocol NutritionResolutionLogging: Sendable {
    func record(_ event: NutritionResolutionLogEvent) async
}

struct NutritionResolutionSystemLogger: NutritionResolutionLogging {
    private let logger = Logger(subsystem: "com.test.FoodLens", category: "NutritionResolution")

    func record(_ event: NutritionResolutionLogEvent) async {
#if DEBUG
        let top = event.topCandidates.prefix(3).joined(separator: "|")
        logger.info("candidate=\(event.candidateID, privacy: .public) original=\(event.originalName, privacy: .public) normalized=\(event.normalizedName, privacy: .public) source=\(event.source.rawValue, privacy: .public) candidates=\(event.candidateCount) top=\(top, privacy: .public) auto_select=\(event.autoSelect) auto_select_reason=\(event.autoSelectReason, privacy: .public) nutrition_resolution=\(event.nutritionResolution, privacy: .public) ui_update=\(event.uiUpdateState, privacy: .public)")
#endif
    }
}

extension NutritionResolutionLogEvent {
    static func search(
        query: NutritionSearchQuery,
        source: NutritionResolutionLogSource,
        result: NutritionSearchResult,
        normalizer: NutritionNormalizer = NutritionNormalizer()
    ) -> NutritionResolutionLogEvent {
        NutritionResolutionLogEvent(
            candidateID: query.candidateID?.uuidString.lowercased() ?? "none",
            originalName: query.originalName,
            normalizedName: normalizer.normalize(query.name).comparisonKey,
            source: source,
            candidateCount: result.candidates.count,
            topCandidates: result.candidates.prefix(3).map { candidate in
                let components = candidate.scoreComponents.map { "\($0.name)=\($0.points)" }.joined(separator: ",")
                return "\(candidate.foodName):\(candidate.score):[\(components)]"
            },
            autoSelect: result.disposition == .automatic,
            autoSelectReason: result.autoSelectReason.rawValue,
            nutritionResolution: result.disposition.logValue,
            uiUpdateState: "not_started"
        )
    }
}

private extension NutritionSearchDisposition {
    var logValue: String {
        switch self {
        case .automatic: "automatic"
        case .selectionRequired: "selection_required"
        case .notFound: "not_found"
        }
    }
}
