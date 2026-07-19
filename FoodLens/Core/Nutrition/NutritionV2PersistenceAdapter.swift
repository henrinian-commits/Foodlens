import Foundation

enum NutritionV2PersistenceMappingError: Error, Equatable {
    case unresolved
    case missingMetadata
    case candidateMismatch
}

struct NutritionV2FoodEntrySnapshot: Equatable, Sendable {
    let candidateID: UUID
    let name: String
    let category: String
    let preparation: String
    let majorIngredients: [String]
    let portion: PortionEstimate
    let nutrition: NutritionFacts
    let sourceMetadata: NutritionV2SourceMetadata
    let confidence: Double
    let isUserEdited: Bool

    init(
        candidate: FoodCandidate,
        resolution: CandidateNutritionResolution
    ) throws {
        guard candidate.id == resolution.candidateID else {
            throw NutritionV2PersistenceMappingError.candidateMismatch
        }
        guard resolution.state == .resolved, let calculated = resolution.calculatedNutrition else {
            throw NutritionV2PersistenceMappingError.unresolved
        }
        guard let metadata = resolution.sourceMetadata else {
            throw NutritionV2PersistenceMappingError.missingMetadata
        }
        candidateID = candidate.id
        name = candidate.name
        category = candidate.category
        preparation = candidate.preparation
        majorIngredients = candidate.majorIngredients
        portion = candidate.portion
        nutrition = calculated.estimated
        sourceMetadata = metadata
        confidence = candidate.confidence
        isUserEdited = candidate.isUserEdited
    }

    func makeFoodEntry(now: Date = .now) -> FoodEntry {
        FoodEntry(
            id: candidateID,
            name: name,
            category: category,
            preparation: preparation,
            majorIngredients: majorIngredients,
            portion: portion,
            nutritionSnapshot: nutrition,
            nutritionSource: sourceMetadata.sourceKind,
            sourceReferenceID: sourceMetadata.sourceID.isEmpty ? nil : sourceMetadata.sourceID,
            sourceDisplayName: persistedSourceDisplayName,
            analysisConfidence: confidence,
            isNutritionOverridden: sourceMetadata.resolutionMethod == .userSelected
                || sourceMetadata.resolutionMethod == .manual,
            isUserEdited: isUserEdited,
            now: now
        )
    }

    var persistedSourceDisplayName: String {
        "\(sourceMetadata.sourceDisplayName) · \(sourceMetadata.officialFoodName) "
            + "(\(sourceMetadata.basis.displayText) 기준)"
    }
}
