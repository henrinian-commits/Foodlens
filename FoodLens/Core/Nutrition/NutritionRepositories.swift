import Foundation

protocol NutritionRepository: Sendable {
    func search(_ query: NutritionSearchQuery) async throws -> NutritionSearchResult
}

struct SeedNutritionRepository: NutritionRepository {
    let resolver: SeedNutritionResolver
    let logger: any NutritionResolutionLogging

    init(
        resolver: SeedNutritionResolver = SeedNutritionResolver(),
        logger: any NutritionResolutionLogging = NutritionResolutionSystemLogger()
    ) {
        self.resolver = resolver
        self.logger = logger
    }

    func search(_ query: NutritionSearchQuery) async throws -> NutritionSearchResult {
        let result: NutritionSearchResult
        if let candidate = resolver.matchCandidate(for: query) {
            result = NutritionSearchResult(
                disposition: .automatic,
                selected: candidate,
                candidates: [candidate],
                source: .seed,
                autoSelectReason: .seedExactAlias
            )
        } else {
            result = NutritionSearchResult(
                disposition: .notFound,
                selected: nil,
                candidates: [],
                source: .seed,
                autoSelectReason: .noCandidates
            )
        }
        await logger.record(.search(query: query, source: .seed, result: result))
        return result
    }
}

struct CompositeNutritionRepository: NutritionRepository {
    let seed: any NutritionRepository
    let remote: (any NutritionRepository)?

    init(
        seed: any NutritionRepository = SeedNutritionRepository(),
        remote: (any NutritionRepository)?
    ) {
        self.seed = seed
        self.remote = remote
    }

    func search(_ query: NutritionSearchQuery) async throws -> NutritionSearchResult {
        let local = try await seed.search(query)
        if local.disposition == .automatic { return local }
        guard let remote else { throw MFDSAnalysisError.missingAPIKey }
        return try await remote.search(query)
    }
}

struct UnavailableNutritionRepository: NutritionRepository {
    let error: MFDSAnalysisError

    func search(_ query: NutritionSearchQuery) async throws -> NutritionSearchResult {
        throw error
    }
}

actor NutritionSearchCache {
    struct Policy: Sendable {
        let successTTL: TimeInterval
        let emptyTTL: TimeInterval

        static let standard = Policy(successTTL: 24 * 60 * 60, emptyTTL: 15 * 60)
    }

    private struct Entry: Sendable {
        let candidates: [NutritionMatchCandidate]
        let expiresAt: Date
    }

    private let policy: Policy
    private var entries: [String: Entry] = [:]

    init(policy: Policy = .standard) {
        self.policy = policy
    }

    func value(for key: String, now: Date = .now) -> [NutritionMatchCandidate]? {
        guard let entry = entries[key] else { return nil }
        guard entry.expiresAt > now else {
            entries[key] = nil
            return nil
        }
        return entry.candidates
    }

    func store(_ candidates: [NutritionMatchCandidate], for key: String, now: Date = .now) {
        let ttl = candidates.isEmpty ? policy.emptyTTL : policy.successTTL
        entries[key] = Entry(candidates: candidates, expiresAt: now.addingTimeInterval(ttl))
    }

    func clear() {
        entries.removeAll()
    }
}
