import Foundation

struct NutritionVocabulary: Sendable {
    struct SynonymGroup: Sendable {
        let canonicalName: String
        let aliases: [String]
        let coreTokens: [String]
        let modifierTokens: [String]
        let cookingTokens: [String]
        let standardFood: Bool
    }

    struct SemanticName: Sendable {
        let canonicalName: String
        let coreTokens: Set<String>
        let modifierTokens: Set<String>
        let cookingTokens: Set<String>
        let standardFood: Bool
    }

    static let standard = NutritionVocabulary()

    private let synonymGroups: [SynonymGroup] = [
        SynonymGroup(
            canonicalName: "계란", aliases: ["계란", "달걀"],
            coreTokens: ["계란"], modifierTokens: [], cookingTokens: [], standardFood: true
        ),
        SynonymGroup(
            canonicalName: "감자튀김", aliases: ["감자튀김", "프렌치프라이", "프라이"],
            coreTokens: ["감자튀김"], modifierTokens: [], cookingTokens: ["튀김"], standardFood: true
        ),
        SynonymGroup(
            canonicalName: "백미밥", aliases: ["백미밥", "흰쌀밥", "흰밥", "쌀밥", "백미", "밥"],
            coreTokens: ["밥"], modifierTokens: ["백미"], cookingTokens: [], standardFood: true
        ),
        SynonymGroup(
            canonicalName: "토마토소스 파스타", aliases: ["토마토 파스타", "토마토소스 파스타"],
            coreTokens: ["파스타"], modifierTokens: ["토마토소스"], cookingTokens: [], standardFood: false
        )
    ]

    private let cookingAliases: [String: String] = [
        "삶은": "삶기", "삶기": "삶기", "삶음": "삶기",
        "구운": "굽기", "굽기": "굽기", "구이": "굽기",
        "튀긴": "튀김", "튀김": "튀김", "프라이": "튀김", "후라이": "부침",
        "볶은": "볶음", "볶기": "볶음", "볶음": "볶음",
        "찐": "찜", "찌기": "찜", "찜": "찜",
        "조린": "조림", "조리기": "조림", "조림": "조림",
        "말이": "말이"
    ]

    // Small extensible food ontology. These are relation heads, not nutrition aliases.
    private let headFoodTerms: Set<String> = [
        "감자튀김", "막국수", "국수", "파스타", "피자", "샐러드", "버거", "햄버거",
        "김치", "밥", "빵", "라면", "우유", "음료", "커피", "바나나", "감자",
        "계란", "달걀", "도시락", "국", "찌개", "탕", "전골", "죽"
    ]

    private let hierarchyParents: Set<String> = [
        "피자", "김치", "빵", "파스타", "샐러드", "밥", "국", "찌개", "탕", "전골",
        "버거", "햄버거", "도시락", "음료"
    ]

    private let productMarkers = [
        "가공", "제품", "브랜드", "상용", "편의점",
        "processed", "product", "commercial", "packaged"
    ]

    func semanticName(for value: String) -> SemanticName? {
        let key = rawKey(value)
        guard let group = synonymGroups.first(where: { group in
            group.aliases.contains { rawKey($0) == key }
        }) else { return nil }
        return SemanticName(
            canonicalName: group.canonicalName,
            coreTokens: Set(group.coreTokens.map(rawKey)),
            modifierTokens: Set(group.modifierTokens.map(rawKey)),
            cookingTokens: Set(group.cookingTokens.map(rawKey)),
            standardFood: group.standardFood
        )
    }

    func canonicalName(for value: String) -> String {
        semanticName(for: value)?.canonicalName ?? value
    }

    func canonicalCookingToken(_ value: String) -> String? {
        let key = rawKey(value)
        if let exact = cookingAliases.first(where: { rawKey($0.key) == key }) { return rawKey(exact.value) }
        return cookingAliases
            .filter { key.contains(rawKey($0.key)) }
            .max { rawKey($0.key).count < rawKey($1.key).count }
            .map { rawKey($0.value) }
    }

    func exactCookingToken(_ value: String) -> String? {
        let key = rawKey(value)
        return cookingAliases.first(where: { rawKey($0.key) == key }).map { rawKey($0.value) }
    }

    func cookingTokens(in value: String) -> Set<String> {
        let key = rawKey(value)
        return Set(cookingAliases.compactMap { alias, canonical in
            key.contains(rawKey(alias)) ? rawKey(canonical) : nil
        })
    }

    func removingCookingTerms(from value: String) -> String {
        cookingAliases.keys
            .map(rawKey)
            .sorted { $0.count > $1.count }
            .reduce(rawKey(value)) { partial, alias in
                partial.replacingOccurrences(of: alias, with: "")
            }
    }

    func longestHeadSuffix(in value: String) -> String? {
        let key = rawKey(value)
        return headFoodTerms
            .map(rawKey)
            .filter { key.hasSuffix($0) }
            .max { $0.count < $1.count }
    }

    func isHierarchyParent(_ token: String) -> Bool {
        hierarchyParents.contains(rawKey(token))
    }

    func indicatesProduct(category: String) -> Bool {
        let key = rawKey(category)
        return productMarkers.contains { key.contains(rawKey($0)) }
    }

    func rawKey(_ value: String) -> String {
        value.precomposedStringWithCanonicalMapping.lowercased().unicodeScalars
            .filter { CharacterSet.alphanumerics.contains($0) }
            .map(String.init)
            .joined()
    }
}
