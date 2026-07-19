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

struct NutritionResolutionRunID: Equatable, Hashable, Sendable {
    let id: UUID

    init(id: UUID = UUID()) {
        self.id = id
    }
}

struct NutritionResolutionRequest: Equatable, Sendable {
    let candidateID: UUID
    let generationID: UUID
    let runID: UUID
    let revision: Int
    let name: String
    let originalName: String
    let searchTerms: [String]
    let category: String
    let preparation: String
    let majorIngredients: [String]
    let portion: PortionEstimate

    init(
        candidate: FoodCandidate,
        generationID: UUID,
        runID: UUID = UUID(),
        revision: Int
    ) {
        candidateID = candidate.id
        self.generationID = generationID
        self.runID = runID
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

    var remoteIdentity: String {
        ([name] + searchTerms + [category, preparation] + majorIngredients)
            .map(LocalNutritionCatalog.normalizedKey)
            .filter { !$0.isEmpty }
            .joined(separator: "|")
    }
}

enum NutritionResolutionFailureKind: String, Equatable, Sendable {
    case candidateTimeout
    case batchTimeout
    case configuration
    case network
    case decoding
    case invalidInput
    case resourceUnavailable
    case missingFinalState
    case duplicateCandidateResult
    case invalidFinalState
    case cancelled
    case unknown
}

struct NutritionResolutionFailure: Equatable, Sendable {
    let kind: NutritionResolutionFailureKind
    let code: String
}

enum NutritionV2ResolutionMethod: String, Equatable, Sendable {
    case automaticLocal
    case automaticRemote
    case userSelected
    case manual
}

struct NutritionV2SourceMetadata: Equatable, Sendable {
    let sourceKind: NutritionSource
    let sourceID: String
    let officialFoodName: String
    let sourceDisplayName: String
    let basis: NutritionBasis
    let basisNutrition: NutritionFacts
    let matchedQuery: String
    let canonicalID: String?
    let resolutionMethod: NutritionV2ResolutionMethod
    let resolvedAt: Date
    let dataVersion: String
}

struct CandidateNutritionResolution: Equatable, Sendable {
    let candidateID: UUID
    let generationID: UUID
    let runID: UUID
    let revision: Int
    let state: NutritionV2ResolutionState
    let calculatedNutrition: CalculatedNutrition?
    let sourceMetadata: NutritionV2SourceMetadata?
    let candidates: [NutritionMatchCandidate]
    let missingModifiers: Set<String>
    let failure: NutritionResolutionFailure?

    var nutrition: NutritionFacts { calculatedNutrition?.estimated ?? .zero }
    var sourceName: String? { sourceMetadata?.sourceDisplayName }
    var sourceID: String? { sourceMetadata?.sourceID }
    var failureReason: String? { failure?.code }

    init(
        request: NutritionResolutionRequest,
        state: NutritionV2ResolutionState,
        calculatedNutrition: CalculatedNutrition? = nil,
        sourceMetadata: NutritionV2SourceMetadata? = nil,
        candidates: [NutritionMatchCandidate] = [],
        missingModifiers: Set<String> = [],
        failure: NutritionResolutionFailure? = nil
    ) {
        candidateID = request.candidateID
        generationID = request.generationID
        runID = request.runID
        revision = request.revision
        self.state = state
        self.calculatedNutrition = calculatedNutrition
        self.sourceMetadata = sourceMetadata
        self.candidates = candidates
        self.missingModifiers = missingModifiers
        self.failure = failure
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
    case configuration
    case network
    case decoding
    case timedOut
    case unavailable
    case resourceUnavailable
}

protocol RemoteNutritionProvider: Sendable {
    /// Implementations must bound resource use and propagate Task cancellation to the underlying request.
    func search(_ request: NutritionResolutionRequest) async throws -> RemoteNutritionResponse
}
