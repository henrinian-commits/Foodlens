import Foundation

enum NutritionIntentSpecificity: String, Equatable, Sendable {
    case standard
    case composite
    case generic
    case product
}

enum NutritionQuerySpecificity: String, CaseIterable, Equatable, Sendable {
    case exact
    case synonym
    case modifierReduced
    case genericFallback

    var penalty: Int {
        switch self {
        case .exact, .synonym: 0
        case .modifierReduced: -15
        case .genericFallback: -30
        }
    }

    var rank: Int {
        switch self {
        case .exact: 0
        case .synonym: 1
        case .modifierReduced: 2
        case .genericFallback: 3
        }
    }
}

struct NutritionSearchVariant: Equatable, Sendable {
    let term: String
    let specificity: NutritionQuerySpecificity
}

struct NutritionSearchIntent: Equatable, Sendable {
    let originalName: String
    let normalizedName: String
    let canonicalName: String
    let coreFoodTokens: Set<String>
    let modifierTokens: Set<String>
    let orderedModifierTokens: [String]
    let cookingMethodTokens: Set<String>
    let ingredientTokens: Set<String>
    let category: String
    let categoryTokens: Set<String>
    let productOrBrandTokens: Set<String>
    let unit: PortionUnit
    let geminiSearchTerms: [String]
    let specificity: NutritionIntentSpecificity
    let isHierarchyParent: Bool
    let forcedQuerySpecificity: NutritionQuerySpecificity?

    func searchVariants(maximumCount: Int = 8) -> [NutritionSearchVariant] {
        var variants: [NutritionSearchVariant] = []
        var seen = Set<String>()
        func append(_ term: String, _ specificity: NutritionQuerySpecificity) {
            let trimmed = term.trimmingCharacters(in: .whitespacesAndNewlines)
            let duplicateKey = trimmed.precomposedStringWithCanonicalMapping.lowercased()
            guard !trimmed.isEmpty, seen.insert(duplicateKey).inserted else { return }
            variants.append(NutritionSearchVariant(term: trimmed, specificity: specificity))
        }

        if let forcedQuerySpecificity {
            append(normalizedName, forcedQuerySpecificity)
            return variants
        }
        append(originalName, .exact)
        append(normalizedName, .exact)
        append(normalizedName.replacingOccurrences(of: " ", with: ""), .exact)
        if canonicalName != normalizedName { append(canonicalName, .synonym) }
        for term in geminiSearchTerms {
            append(term, specificityForExternalTerm(term))
        }

        if orderedModifierTokens.count > 1 {
            for index in 1..<orderedModifierTokens.count {
                let reduced = Array(orderedModifierTokens.dropFirst(index)) + coreFoodTokens.sorted()
                append(reduced.joined(separator: " "), .modifierReduced)
            }
        }
        append(coreFoodTokens.sorted().joined(separator: " "), .genericFallback)
        return Array(variants.prefix(maximumCount))
    }

    var genericFallbackTerm: String? {
        let term = coreFoodTokens.sorted().joined(separator: " ")
        guard !term.isEmpty, NutritionVocabulary.standard.rawKey(term)
                != NutritionVocabulary.standard.rawKey(normalizedName) else { return nil }
        return term
    }

    private func specificityForExternalTerm(_ term: String) -> NutritionQuerySpecificity {
        let key = NutritionVocabulary.standard.rawKey(term)
        let coreCovered = coreFoodTokens.allSatisfy(key.contains)
        let modifierCount = modifierTokens.filter(key.contains).count
        guard coreCovered else { return .modifierReduced }
        if modifierCount == modifierTokens.count { return .synonym }
        let coreOnlyKey = NutritionVocabulary.standard.rawKey(coreFoodTokens.sorted().joined())
        return modifierCount == 0 && key == coreOnlyKey ? .genericFallback : .modifierReduced
    }
}
