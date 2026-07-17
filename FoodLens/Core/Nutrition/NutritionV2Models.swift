import Foundation

enum NutritionV2ResolutionState: String, Equatable, Sendable {
    case unresolved
    case resolving
    case resolved
    case needsSelection
    case notFound
    case unitMismatch
    case failed
    case cancelled

    var isFinal: Bool { self != .unresolved && self != .resolving }
}

struct NutritionResolutionGeneration: Equatable, Hashable, Sendable {
    let id: UUID

    init(id: UUID = UUID()) {
        self.id = id
    }
}

struct NutritionResolutionRequest: Equatable, Sendable {
    let candidateID: UUID
    let generationID: UUID
    let revision: Int
    let name: String
    let originalName: String
    let searchTerms: [String]
    let category: String
    let preparation: String
    let majorIngredients: [String]
    let portion: PortionEstimate

    init(candidate: FoodCandidate, generationID: UUID, revision: Int) {
        candidateID = candidate.id
        self.generationID = generationID
        self.revision = revision
        name = candidate.name
        originalName = candidate.originalName
        searchTerms = candidate.searchTerms
        category = candidate.category
        preparation = candidate.preparation
        majorIngredients = candidate.majorIngredients
        portion = candidate.portion
    }

    var deduplicationKey: String {
        let normalized = LocalNutritionCatalog.normalizedKey(name)
        return "\(candidateID.uuidString)|\(revision)|\(normalized)|\(portion.unit.rawValue)"
    }
}

struct CandidateNutritionResolution: Equatable, Sendable {
    let candidateID: UUID
    let generationID: UUID
    let revision: Int
    let state: NutritionV2ResolutionState
    let nutrition: NutritionFacts
    let sourceName: String?
    let sourceID: String?
    let candidates: [NutritionMatchCandidate]
    let missingModifiers: Set<String>
    let failureReason: String?

    init(
        request: NutritionResolutionRequest,
        state: NutritionV2ResolutionState,
        nutrition: NutritionFacts = .zero,
        sourceName: String? = nil,
        sourceID: String? = nil,
        candidates: [NutritionMatchCandidate] = [],
        missingModifiers: Set<String> = [],
        failureReason: String? = nil
    ) {
        candidateID = request.candidateID
        generationID = request.generationID
        revision = request.revision
        self.state = state
        self.nutrition = nutrition
        self.sourceName = sourceName
        self.sourceID = sourceID
        self.candidates = candidates
        self.missingModifiers = missingModifiers
        self.failureReason = failureReason
    }

    static func unresolved(_ request: NutritionResolutionRequest) -> Self {
        Self(request: request, state: .unresolved)
    }
}

enum RemoteNutritionMatchKind: String, Equatable, Sendable {
    case exact
    case modifierLoss
    case genericFallback
}

struct RemoteNutritionMatch: Equatable, Sendable {
    let candidate: NutritionMatchCandidate
    let kind: RemoteNutritionMatchKind
    let missingModifiers: Set<String>

    init(
        candidate: NutritionMatchCandidate,
        kind: RemoteNutritionMatchKind,
        missingModifiers: Set<String> = []
    ) {
        self.candidate = candidate
        self.kind = kind
        self.missingModifiers = missingModifiers
    }
}

struct RemoteNutritionResponse: Equatable, Sendable {
    let matches: [RemoteNutritionMatch]

    static let empty = RemoteNutritionResponse(matches: [])
}

enum RemoteNutritionProviderError: Error, Equatable, Sendable {
    case unavailable
    case timedOut
}

protocol RemoteNutritionProvider: Sendable {
    func search(_ request: NutritionResolutionRequest) async throws -> RemoteNutritionResponse
}
