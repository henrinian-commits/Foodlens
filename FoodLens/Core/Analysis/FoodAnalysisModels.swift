import Foundation

struct AnalysisWarning: Identifiable, Equatable, Sendable {
    let id: UUID
    let candidateID: UUID?
    let message: String

    init(id: UUID = UUID(), candidateID: UUID? = nil, message: String) {
        self.id = id
        self.candidateID = candidateID
        self.message = message
    }
}

struct FoodAnalysisResult: Equatable, Sendable {
    let id: UUID
    var candidates: [FoodCandidate]
    var warnings: [AnalysisWarning]

    init(id: UUID = UUID(), candidates: [FoodCandidate], warnings: [AnalysisWarning] = []) {
        self.id = id
        self.candidates = candidates
        self.warnings = warnings
    }

    var isPartial: Bool { !warnings.isEmpty || candidates.contains(where: \.requiresConfirmation) }
}

struct FoodCandidate: Identifiable, Equatable, Sendable {
    let id: UUID
    var name: String
    var searchName: String
    var category: String
    var preparation: String
    var majorIngredients: [String]
    var portion: PortionEstimate
    var nutrition: NutritionFacts
    var confidence: Double
    var isUserEdited: Bool
    var requiresConfirmation: Bool

    init(
        id: UUID = UUID(), name: String, searchName: String = "", category: String = "",
        preparation: String = "", majorIngredients: [String] = [], portion: PortionEstimate,
        nutrition: NutritionFacts, confidence: Double = 0.5, isUserEdited: Bool = false,
        requiresConfirmation: Bool = false
    ) {
        self.id = id
        self.name = name
        self.searchName = searchName.isEmpty ? name : searchName
        self.category = category
        self.preparation = preparation
        self.majorIngredients = majorIngredients
        self.portion = portion
        self.nutrition = nutrition
        self.confidence = min(max(confidence.isFinite ? confidence : 0, 0), 1)
        self.isUserEdited = isUserEdited
        self.requiresConfirmation = requiresConfirmation
    }

    var validationMessage: String? {
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return "음식 이름을 입력해 주세요." }
        let values = [portion.estimatedAmount, portion.minimumAmount, portion.maximumAmount,
                      portion.count, nutrition.energyKcal, nutrition.carbohydrateGrams,
                      nutrition.proteinGrams, nutrition.fatGrams]
        guard values.allSatisfy({ $0.isFinite && $0 >= 0 }), portion.count > 0 else { return "0 이상의 유효한 숫자를 입력해 주세요." }
        guard portion.minimumAmount <= portion.estimatedAmount,
              portion.estimatedAmount <= portion.maximumAmount else { return "최소값, 예상값, 최대값 순서를 확인해 주세요." }
        guard !requiresConfirmation else { return "확인이 필요한 추정값을 수정하거나 삭제해 주세요." }
        return nil
    }

    var confidenceLabel: String {
        confidence >= 0.75 ? "높음" : confidence >= 0.45 ? "보통" : "낮음"
    }
}
