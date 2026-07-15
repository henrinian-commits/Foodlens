import Foundation

struct GeminiValidatedFood: Equatable, Sendable {
    let index: Int
    let nameKo: String
    let searchTermsKo: [String]
    let foodClass: String
    let cookingMethods: [String]
    let majorIngredients: [String]
    let estimated: Double
    let minimum: Double
    let maximum: Double
    let unit: PortionUnit
    let count: Double
    let position: FoodPosition?
    let confidence: Double
    let requiresConfirmation: Bool
    let questions: [String]
    let normalizationViolations: [GeminiSemanticViolation]
}

struct GeminiRejectedFood: Equatable, Sendable {
    let sourceIndex: Int
    let violation: GeminiSemanticViolation
}

struct GeminiValidationResult: Equatable, Sendable {
    let isAnalyzable: Bool
    let failureReason: FoodAnalysisFailureReason?
    let warnings: [String]
    let foods: [GeminiValidatedFood]
    let rejectedFoods: [GeminiRejectedFood]
    let normalizationViolations: [GeminiSemanticViolation]

    var firstSemanticViolation: GeminiSemanticViolation? {
        rejectedFoods.first?.violation
            ?? foods.lazy.compactMap(\.normalizationViolations.first).first
            ?? normalizationViolations.first
    }
}

struct GeminiResponseValidator {
    private let maximumStringLength = 80
    private let maximumPortionAmount = 5_000.0

    func validate(_ response: GeminiAnalysisResponseDTO) throws -> GeminiValidationResult {
        guard response.schemaVersion == GeminiAnalysisSchema.version else {
            throw GeminiAnalysisError.semanticValidation(.unsupportedSchemaVersion)
        }

        var responseViolations: [GeminiSemanticViolation] = []
        if response.foodCount != response.foods.count {
            responseViolations.append(.foodCountMismatch)
        }
        if hasInvalidIndexes(response.foods) {
            responseViolations.append(.duplicateIndex)
        }

        let warnings = normalizeStrings(response.warnings, maximumCount: 3)
        guard response.isAnalyzable else {
            return GeminiValidationResult(
                isAnalyzable: false,
                failureReason: FoodAnalysisFailureReason(modelValue: response.failureReason),
                warnings: warnings,
                foods: [],
                rejectedFoods: [],
                normalizationViolations: responseViolations
            )
        }

        var accepted: [GeminiValidatedFood] = []
        var rejected: [GeminiRejectedFood] = []
        let limitedFoods = response.foods.prefix(GeminiAnalysisSchema.maximumFoodCount)
        for (sourceIndex, food) in limitedFoods.enumerated() {
            switch validate(food, normalizedIndex: sourceIndex) {
            case .success(let normalized):
                accepted.append(normalized)
            case .failure(let violation):
                rejected.append(GeminiRejectedFood(sourceIndex: sourceIndex, violation: violation))
            }
        }
        if response.foods.count > GeminiAnalysisSchema.maximumFoodCount {
            for sourceIndex in GeminiAnalysisSchema.maximumFoodCount..<response.foods.count {
                rejected.append(GeminiRejectedFood(sourceIndex: sourceIndex, violation: .tooManyFoods))
            }
        }

        return GeminiValidationResult(
            isAnalyzable: true,
            failureReason: nil,
            warnings: warnings,
            foods: accepted,
            rejectedFoods: rejected,
            normalizationViolations: responseViolations
        )
    }

    private func validate(
        _ food: GeminiAnalysisResponseDTO.Food,
        normalizedIndex: Int
    ) -> Result<GeminiValidatedFood, GeminiSemanticViolation> {
        let name = normalizeString(food.nameKo)
        guard !name.isEmpty else { return .failure(.emptyName) }

        let portion = food.portion
        guard let estimated = portion.estimated,
              let minimum = portion.min,
              let maximum = portion.max,
              let count = portion.count,
              [estimated, minimum, maximum, count].allSatisfy(\.isFinite),
              [estimated, minimum, maximum, count].allSatisfy({ $0 > 0 }),
              minimum <= estimated,
              estimated <= maximum,
              maximum <= maximumPortionAmount,
              count <= 100 else {
            return .failure(.invalidPortion)
        }

        let unit: PortionUnit
        switch portion.unit {
        case "g": unit = .gram
        case "ml": unit = .milliliter
        default: return .failure(.invalidUnit)
        }

        var violations: [GeminiSemanticViolation] = []
        let rawSearchTerms = normalizeStrings(food.searchTermsKo, maximumCount: 2)
        let searchTerms = rawSearchTerms.isEmpty ? [name] : rawSearchTerms
        if rawSearchTerms.isEmpty || food.searchTermsKo.count > 2 {
            violations.append(.invalidArrayString)
        }

        let confidence: Double
        var requiresConfirmation = food.requiresConfirmation
        if let value = food.confidence, value.isFinite, (0...1).contains(value) {
            confidence = value
        } else {
            confidence = 0
            requiresConfirmation = true
            violations.append(.invalidConfidence)
        }

        let normalizedPosition = normalizePosition(food.position)
        if food.position != nil, normalizedPosition == nil {
            violations.append(.invalidPosition)
        }
        if food.nameKo.count > maximumStringLength || food.foodClass.count > maximumStringLength {
            violations.append(.stringTooLong)
        }
        if food.cookingMethods.count > 1 || food.majorIngredients.count > 3 || food.questions.count > 1 {
            violations.append(.tooManyArrayItems)
        }

        return .success(GeminiValidatedFood(
            index: normalizedIndex,
            nameKo: name,
            searchTermsKo: searchTerms,
            foodClass: normalizeString(food.foodClass),
            cookingMethods: normalizeStrings(food.cookingMethods, maximumCount: 1),
            majorIngredients: normalizeStrings(food.majorIngredients, maximumCount: 3),
            estimated: estimated,
            minimum: minimum,
            maximum: maximum,
            unit: unit,
            count: count,
            position: normalizedPosition,
            confidence: confidence,
            requiresConfirmation: requiresConfirmation,
            questions: normalizeStrings(food.questions, maximumCount: 1),
            normalizationViolations: unique(violations)
        ))
    }

    private func hasInvalidIndexes(_ foods: [GeminiAnalysisResponseDTO.Food]) -> Bool {
        var indexes = Set<Int>()
        for (position, food) in foods.enumerated() {
            guard let index = food.index,
                  index == position,
                  indexes.insert(index).inserted else {
                return true
            }
        }
        return false
    }

    private func normalizePosition(_ position: GeminiAnalysisResponseDTO.Food.Position?) -> FoodPosition? {
        guard let position,
              let x = position.x,
              let y = position.y,
              let width = position.width,
              let height = position.height,
              [x, y, width, height].allSatisfy(\.isFinite),
              width > 0,
              height > 0 else {
            return nil
        }

        let left = min(max(x, 0), 1)
        let top = min(max(y, 0), 1)
        let right = min(max(x + width, 0), 1)
        let bottom = min(max(y + height, 0), 1)
        guard right > left, bottom > top else { return nil }
        return FoodPosition(x: left, y: top, width: right - left, height: bottom - top)
    }

    private func normalizeStrings(_ values: [String], maximumCount: Int) -> [String] {
        Array(values.lazy.map(normalizeString).filter { !$0.isEmpty }.prefix(maximumCount))
    }

    private func normalizeString(_ value: String) -> String {
        String(value.trimmingCharacters(in: .whitespacesAndNewlines).prefix(maximumStringLength))
    }

    private func unique(_ values: [GeminiSemanticViolation]) -> [GeminiSemanticViolation] {
        var seen = Set<GeminiSemanticViolation>()
        return values.filter { seen.insert($0).inserted }
    }
}
