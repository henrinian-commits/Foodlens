import Foundation

struct NutritionScoringPolicy: Equatable, Sendable {
    let exactName = 35
    let exactAlias = 25
    let coreFood = 40
    let coreMismatch = -60
    let modifierMatch = 12
    let missingModifier = -20
    let conflictingModifier = -8
    let cookingMatch = 12
    let missingCooking = -25
    let conflictingCooking = -30
    let categoryMatch = 8
    let ingredientMatch = 6
    let representativeName = 15
    let productMatch = 20
    let productMismatch = -25
    let commercialMismatch = -10
    let validBasis = 10
    let unitMismatch = -60
    let generalFood = 5

    static let standard = NutritionScoringPolicy()
}

struct NutritionCandidateScorer: Sendable {
    let normalizer: NutritionNormalizer
    let policy: NutritionScoringPolicy

    func score(
        _ candidate: NutritionMatchCandidate,
        for intent: NutritionSearchIntent
    ) -> NutritionMatchCandidate {
        let sourceQuery = NutritionSearchQuery(
            name: candidate.foodName,
            category: candidate.category,
            portion: PortionEstimate(
                estimatedAmount: candidate.basis.amount,
                minimumAmount: candidate.basis.amount,
                maximumAmount: candidate.basis.amount,
                unit: candidate.basis.unit
            )
        )
        let source = normalizer.intent(for: sourceQuery)
        let vocabulary = normalizer.vocabulary
        let queryKey = vocabulary.rawKey(intent.normalizedName)
        let sourceKey = vocabulary.rawKey(candidate.foodName)
        let queryCanonical = vocabulary.rawKey(intent.canonicalName)
        let sourceCanonical = vocabulary.rawKey(source.canonicalName)
        var components: [NutritionScoreComponent] = []
        var reasons: [NutritionMatchReason] = []
        var matchedTokens = Set<String>()

        add(queryKey == sourceKey, "exactName", policy.exactName, .exactName, &components, &reasons)
        add(queryCanonical == sourceCanonical, "exactAlias", policy.exactAlias, .searchTerm, &components, &reasons)

        let coreMatches = intent.coreFoodTokens.intersection(source.coreFoodTokens)
        if coreMatches.isEmpty {
            add(true, "coreMismatch", policy.coreMismatch, .coreFood, &components, &reasons)
        } else {
            add(true, "coreName", policy.coreFood, .coreFood, &components, &reasons)
            matchedTokens.formUnion(coreMatches)
        }

        let modifierMatches = intent.modifierTokens.intersection(source.modifierTokens)
        let missingModifiers = intent.modifierTokens.subtracting(source.modifierTokens)
        let conflictingModifiers = source.modifierTokens.subtracting(intent.modifierTokens)
        addRepeated(modifierMatches.count, "modifierMatch", policy.modifierMatch, .modifier, &components, &reasons)
        addRepeated(missingModifiers.count, "missingModifier", policy.missingModifier, .missingModifier, &components, &reasons)
        addRepeated(min(conflictingModifiers.count, 3), "conflictingModifier", policy.conflictingModifier,
                    .conflictingModifier, &components, &reasons)
        matchedTokens.formUnion(modifierMatches)

        let cookingMatches = intent.cookingMethodTokens.intersection(source.cookingMethodTokens)
        let missingCooking = intent.cookingMethodTokens.subtracting(source.cookingMethodTokens)
        let conflictingCooking = source.cookingMethodTokens.subtracting(intent.cookingMethodTokens)
        addRepeated(cookingMatches.count, "cookingMatch", policy.cookingMatch, .preparation, &components, &reasons)
        addRepeated(missingCooking.count, "missingCooking", policy.missingCooking, .preparation, &components, &reasons)
        addRepeated(conflictingCooking.count, "conflictingCooking", policy.conflictingCooking,
                    .preparation, &components, &reasons)
        matchedTokens.formUnion(cookingMatches)

        add(tokenOverlap(intent.categoryTokens, source.categoryTokens), "categoryMatch", policy.categoryMatch,
            .category, &components, &reasons)
        let searchableSource = sourceKey + vocabulary.rawKey(candidate.category)
        let ingredientMatches = intent.ingredientTokens.filter(searchableSource.contains)
        addRepeated(min(ingredientMatches.count, 3), "ingredientMatch", policy.ingredientMatch,
                    .ingredient, &components, &reasons)
        matchedTokens.formUnion(ingredientMatches)

        let representativeKey = vocabulary.rawKey(candidate.representativeName)
        add(!representativeKey.isEmpty && representativeKey == queryCanonical,
            "representativeName", policy.representativeName, .representativeName, &components, &reasons)
        scoreProduct(candidate, intent: intent, components: &components, reasons: &reasons)
        add(true, candidate.basis.unit == intent.unit ? "validBasis" : "unitMismatch",
            candidate.basis.unit == intent.unit ? policy.validBasis : policy.unitMismatch,
            .validBasis, &components, &reasons)
        add(true, "querySpecificity", candidate.querySpecificity.penalty,
            .querySpecificity, &components, &reasons)

        var result = candidate
        result.normalizedSourceName = normalizer.normalize(candidate.foodName).comparisonKey
        result.score = max(components.reduce(0) { $0 + $1.points }, 0)
        result.reasons = Array(Set(reasons))
        result.matchedTokens = matchedTokens
        result.missingModifiers = missingModifiers
        result.conflictingModifiers = conflictingModifiers
        result.scoreComponents = components
        result.recommendationReason = recommendation(for: result)
        return result
    }

    private func scoreProduct(
        _ candidate: NutritionMatchCandidate,
        intent: NutritionSearchIntent,
        components: inout [NutritionScoreComponent],
        reasons: inout [NutritionMatchReason]
    ) {
        let vocabulary = normalizer.vocabulary
        let makerKey = vocabulary.rawKey(candidate.makerName)
        if intent.specificity == .product {
            let brandMatch = !makerKey.isEmpty && (vocabulary.rawKey(intent.originalName).contains(makerKey)
                || intent.geminiSearchTerms.contains { vocabulary.rawKey($0).contains(makerKey) })
            add(true, brandMatch ? "productMatch" : "productMismatch",
                brandMatch ? policy.productMatch : policy.productMismatch,
                .productType, &components, &reasons)
        } else if candidate.isCommercialProduct {
            add(true, "commercialMismatch", policy.commercialMismatch, .productType, &components, &reasons)
        } else {
            add(true, "generalFood", policy.generalFood, .productType, &components, &reasons)
        }
    }

    private func recommendation(for candidate: NutritionMatchCandidate) -> String {
        if !candidate.missingModifiers.isEmpty {
            return "기본 음식 후보 · \(candidate.missingModifiers.sorted().joined(separator: "·")) 포함 여부 확인 필요"
        }
        if candidate.querySpecificity == .genericFallback { return "핵심 음식명으로 찾은 후보" }
        if candidate.scoreComponents.contains(where: { $0.name == "exactName" || $0.name == "exactAlias" }) {
            return "음식명과 핵심 요소가 일치"
        }
        return "핵심 음식과 기준량이 유사"
    }

    private func tokenOverlap(_ lhs: Set<String>, _ rhs: Set<String>) -> Bool {
        !lhs.isDisjoint(with: rhs) || lhs.contains { left in
            rhs.contains { $0.contains(left) || left.contains($0) }
        }
    }

    private func add(
        _ condition: Bool,
        _ name: String,
        _ points: Int,
        _ reason: NutritionMatchReason,
        _ components: inout [NutritionScoreComponent],
        _ reasons: inout [NutritionMatchReason]
    ) {
        guard condition, points != 0 else { return }
        components.append(NutritionScoreComponent(name: name, points: points))
        reasons.append(reason)
    }

    private func addRepeated(
        _ count: Int,
        _ name: String,
        _ points: Int,
        _ reason: NutritionMatchReason,
        _ components: inout [NutritionScoreComponent],
        _ reasons: inout [NutritionMatchReason]
    ) {
        guard count > 0 else { return }
        add(true, name, points * count, reason, &components, &reasons)
    }
}
