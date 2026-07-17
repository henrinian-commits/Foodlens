import Foundation

struct NutritionNormalizedName: Equatable, Sendable {
    let display: String
    let comparisonKey: String
    let words: Set<String>
}

struct NutritionNormalizer: Sendable {
    let vocabulary: NutritionVocabulary

    init(vocabulary: NutritionVocabulary = .standard) {
        self.vocabulary = vocabulary
    }

    func normalize(_ value: String) -> NutritionNormalizedName {
        let display = normalizedDisplay(value)
        let rawKey = Self.rawComparisonKey(display)
        let key = vocabulary.semanticName(for: display).map {
            vocabulary.rawKey($0.canonicalName)
        } ?? rawKey
        return NutritionNormalizedName(
            display: display,
            comparisonKey: key,
            words: Set(display.split(separator: " ").map(String.init))
        )
    }

    func searchVariants(name: String, searchTerms: [String]) -> [String] {
        var values = [name] + searchTerms
        values.append(contentsOf: parentheticalParts(name))
        if let open = name.firstIndex(of: "(") {
            values.append(String(name[..<open]))
        }

        var seen = Set<String>()
        return values.compactMap {
            let display = normalizedDisplay($0)
            guard !display.isEmpty else { return nil }
            let key = normalize(display).comparisonKey
            guard seen.insert(key).inserted else { return nil }
            return display
        }
    }

    func intent(for query: NutritionSearchQuery) -> NutritionSearchIntent {
        let normalized = normalizedDisplay(query.name)
        let semantic = vocabulary.semanticName(for: normalized)
        let parsed = parseName(semantic?.canonicalName ?? normalized, semantic: semantic)
        let ingredients = tokenSet(query.majorIngredients)
        let categoryTokens = tokenSet([query.category])
        let isProduct = vocabulary.indicatesProduct(category: query.category)
        let hierarchyParent = parsed.core.count == 1
            && parsed.modifiers.isEmpty
            && parsed.cooking.isEmpty
            && parsed.core.contains(where: vocabulary.isHierarchyParent)
        let specificity: NutritionIntentSpecificity
        if isProduct {
            specificity = .product
        } else if hierarchyParent {
            specificity = .generic
        } else if parsed.modifiers.count >= 2 || (!parsed.modifiers.isEmpty && semantic?.standardFood != true) {
            specificity = .composite
        } else {
            specificity = .standard
        }
        return NutritionSearchIntent(
            originalName: query.originalName,
            normalizedName: normalized,
            canonicalName: semantic?.canonicalName ?? normalized,
            coreFoodTokens: parsed.core,
            modifierTokens: Set(parsed.modifiers),
            orderedModifierTokens: parsed.modifiers,
            cookingMethodTokens: parsed.cooking.union(tokenSet([query.preparation]).compactMapSet {
                vocabulary.canonicalCookingToken($0)
            }),
            ingredientTokens: ingredients,
            category: query.category,
            categoryTokens: categoryTokens,
            productOrBrandTokens: isProduct ? Set(parsed.modifiers) : [],
            unit: query.portion.unit,
            geminiSearchTerms: query.searchTerms,
            specificity: specificity,
            isHierarchyParent: hierarchyParent,
            forcedQuerySpecificity: query.forcedQuerySpecificity
        )
    }

    func normalizedDisplay(_ value: String) -> String {
        let folded = value.precomposedStringWithCanonicalMapping.lowercased()
        let punctuation = CharacterSet.punctuationCharacters
            .subtracting(CharacterSet(charactersIn: "()"))
        let scalars = folded.unicodeScalars.map { punctuation.contains($0) ? " " : String($0) }.joined()
        return scalars.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func parentheticalParts(_ value: String) -> [String] {
        let pattern = #"\(([^()]*)\)"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let range = NSRange(value.startIndex..., in: value)
        return regex.matches(in: value, range: range).compactMap { match in
            guard let swiftRange = Range(match.range(at: 1), in: value) else { return nil }
            return String(value[swiftRange])
        }
    }

    private func parseName(
        _ value: String,
        semantic: NutritionVocabulary.SemanticName?
    ) -> (core: Set<String>, modifiers: [String], cooking: Set<String>) {
        if let semantic {
            return (semantic.coreTokens, semantic.modifierTokens.sorted(), semantic.cookingTokens)
        }
        let words = normalizedDisplay(value).split(separator: " ").map(String.init)
        var cooking = vocabulary.cookingTokens(in: value)
        var contentWords = words.filter { vocabulary.exactCookingToken($0) == nil }
        let headWord = contentWords.popLast() ?? normalizedDisplay(value)
        let semanticHead = vocabulary.semanticName(for: headWord)
        if let semanticHead {
            cooking.formUnion(semanticHead.cookingTokens)
            return (
                semanticHead.coreTokens,
                contentWords.map(vocabulary.rawKey) + semanticHead.modifierTokens.sorted(),
                cooking
            )
        }
        let headKey = vocabulary.rawKey(headWord)
        let foodKey = vocabulary.removingCookingTerms(from: headWord)
        if let foodSemantic = vocabulary.semanticName(for: foodKey) {
            cooking.formUnion(foodSemantic.cookingTokens)
            return (
                foodSemantic.coreTokens,
                contentWords.map(vocabulary.rawKey) + foodSemantic.modifierTokens.sorted(),
                cooking
            )
        }
        if let suffix = vocabulary.longestHeadSuffix(in: foodKey) {
            let prefix = String(foodKey.dropLast(suffix.count))
            var modifiers = contentWords.map(vocabulary.rawKey)
            if !prefix.isEmpty, vocabulary.canonicalCookingToken(prefix) == nil { modifiers.append(prefix) }
            return ([suffix], modifiers, cooking)
        }
        return ([foodKey.isEmpty ? headKey : foodKey], contentWords.map(vocabulary.rawKey), cooking)
    }

    private func tokenSet(_ values: [String]) -> Set<String> {
        Set(values.flatMap { value in
            let display = normalizedDisplay(value)
            let words = display.split(separator: " ").map(String.init)
            return words.isEmpty ? [vocabulary.rawKey(display)] : words.map(vocabulary.rawKey)
        }.filter { !$0.isEmpty })
    }

    private static func rawComparisonKey(_ value: String) -> String {
        value.precomposedStringWithCanonicalMapping.lowercased().unicodeScalars
            .filter { CharacterSet.alphanumerics.contains($0) }
            .map(String.init)
            .joined()
    }
}

private extension Set where Element == String {
    func compactMapSet(_ transform: (String) -> String?) -> Set<String> {
        Set(compactMap(transform))
    }
}
