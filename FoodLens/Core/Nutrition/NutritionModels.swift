import Foundation

enum NutritionResolutionState: String, Equatable, Sendable {
    case idle
    case searching
    case automaticMatch
    case selectedMatch
    case needsSelection
    case notFound
    case unitMismatch
    case configurationError
    case networkError
    case timeout
    case resourceUnavailable
    case cancelled
    case manual

    var isResolved: Bool {
        self == .automaticMatch || self == .selectedMatch || self == .manual
    }

    // Compatibility names keep older fixtures readable while runtime uses explicit states.
    static var unresolved: Self { .idle }
    static var resolved: Self { .automaticMatch }
    static var selectionRequired: Self { .needsSelection }
    static var unavailable: Self { .networkError }
}

enum NutritionSelectionKind: String, Equatable, Sendable {
    case automatic
    case user
    case manual
}

struct NutritionBasis: Equatable, Sendable {
    let amount: Double
    let unit: PortionUnit

    var displayText: String {
        "\(amount.formatted(.number.precision(.fractionLength(0...2))))\(unit.symbol)"
    }
}

struct NutritionSourceMetadata: Equatable, Sendable {
    let referenceID: String
    let sourceName: String
    let foodName: String
    let basis: NutritionBasis
    let selectionKind: NutritionSelectionKind

    var storedDisplayName: String {
        "\(sourceName) (\(basis.displayText) 기준)"
    }
}

struct NutritionSearchQuery: Equatable, Sendable {
    let candidateID: UUID?
    let originalName: String
    let name: String
    let searchTerms: [String]
    let category: String
    let preparation: String
    let majorIngredients: [String]
    let portion: PortionEstimate
    let forcedQuerySpecificity: NutritionQuerySpecificity?

    init(
        candidateID: UUID? = nil,
        originalName: String? = nil,
        name: String,
        searchTerms: [String] = [],
        category: String = "",
        preparation: String = "",
        majorIngredients: [String] = [],
        forcedQuerySpecificity: NutritionQuerySpecificity? = nil,
        portion: PortionEstimate
    ) {
        self.candidateID = candidateID
        self.originalName = originalName ?? name
        self.name = name
        self.searchTerms = searchTerms
        self.category = category
        self.preparation = preparation
        self.majorIngredients = majorIngredients
        self.forcedQuerySpecificity = forcedQuerySpecificity
        self.portion = portion
    }
}

enum NutritionMatchReason: String, Equatable, Sendable {
    case exactName
    case searchTerm
    case representativeName
    case containedName
    case category
    case preparation
    case productType
    case validBasis
    case coreFood
    case modifier
    case missingModifier
    case conflictingModifier
    case ingredient
    case querySpecificity

    var displayName: String {
        switch self {
        case .exactName: "음식명 일치"
        case .searchTerm: "검색어 일치"
        case .representativeName: "대표 식품명 일치"
        case .containedName: "이름 일부 일치"
        case .category: "분류 일치"
        case .preparation: "조리 방식 일치"
        case .productType: "제품 유형 일치"
        case .validBasis: "기준량 확인"
        case .coreFood: "핵심 음식 일치"
        case .modifier: "수식어 일치"
        case .missingModifier: "수식어 누락"
        case .conflictingModifier: "다른 수식어 포함"
        case .ingredient: "주요 재료 일치"
        case .querySpecificity: "검색 구체성"
        }
    }
}

struct NutritionScoreComponent: Equatable, Sendable {
    let name: String
    let points: Int
}

struct NutritionMatchCandidate: Identifiable, Equatable, Sendable {
    let id: String
    let foodName: String
    let representativeName: String
    let category: String
    let dataGroup: String
    let dataClass: String
    let makerName: String
    let sourceName: String
    let sourceCode: String
    let basis: NutritionBasis
    let nutritionPerBasis: NutritionFacts
    let servingReference: String
    let foodWeight: String
    let dataDate: String
    var score: Int
    var reasons: [NutritionMatchReason]
    var normalizedSourceName: String = ""
    var matchedQuery: String = ""
    var querySpecificity: NutritionQuerySpecificity = .exact
    var matchedTokens: Set<String> = []
    var missingModifiers: Set<String> = []
    var conflictingModifiers: Set<String> = []
    var scoreComponents: [NutritionScoreComponent] = []
    var recommendationReason: String = ""

    var isCommercialProduct: Bool {
        dataClass.contains("상용제품") || !makerName.isEmpty
    }
}

enum NutritionSearchDisposition: Equatable, Sendable {
    case automatic
    case selectionRequired
    case notFound
}

enum NutritionSearchSource: String, Equatable, Sendable {
    case unknown
    case seed
    case mfds
}

enum NutritionAutoSelectReason: String, Equatable, Sendable {
    case notEvaluated = "not_evaluated"
    case seedExactAlias = "seed_exact_alias"
    case mfdsExactName = "mfds_exact_name"
    case scoreThreshold = "score_threshold"
    case broadFood = "broad_food_requires_selection"
    case insufficientScore = "insufficient_score"
    case insufficientLead = "insufficient_lead"
    case noCandidates = "no_candidates"
    case mediumRiskScore = "medium_risk_score"
    case highRisk = "high_risk_requires_selection"
    case genericFallback = "generic_fallback_requires_selection"
    case missingModifiers = "missing_modifiers"
    case conflictingModifiers = "conflicting_modifiers"
}

struct NutritionSearchResult: Equatable, Sendable {
    let disposition: NutritionSearchDisposition
    let selected: NutritionMatchCandidate?
    let candidates: [NutritionMatchCandidate]
    let source: NutritionSearchSource
    let autoSelectReason: NutritionAutoSelectReason
    let risk: NutritionMatchRisk

    init(
        disposition: NutritionSearchDisposition,
        selected: NutritionMatchCandidate?,
        candidates: [NutritionMatchCandidate],
        source: NutritionSearchSource = .unknown,
        autoSelectReason: NutritionAutoSelectReason = .notEvaluated,
        risk: NutritionMatchRisk = .high
    ) {
        self.disposition = disposition
        self.selected = selected
        self.candidates = candidates
        self.source = source
        self.autoSelectReason = autoSelectReason
        self.risk = risk
    }

    var scoreLead: Int {
        guard let first = candidates.first else { return 0 }
        return first.score - (candidates.dropFirst().first?.score ?? 0)
    }

    func sourced(_ source: NutritionSearchSource) -> NutritionSearchResult {
        NutritionSearchResult(
            disposition: disposition,
            selected: selected,
            candidates: candidates,
            source: source,
            autoSelectReason: autoSelectReason,
            risk: risk
        )
    }

    static let notFound = NutritionSearchResult(
        disposition: .notFound,
        selected: nil,
        candidates: [],
        autoSelectReason: .noCandidates
    )
}

struct CalculatedNutrition: Equatable, Sendable {
    let estimated: NutritionFacts
    let minimum: NutritionFacts
    let maximum: NutritionFacts
}
