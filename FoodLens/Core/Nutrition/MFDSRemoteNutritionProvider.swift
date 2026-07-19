import Foundation

struct MFDSRemoteNutritionProviderV2: RemoteNutritionProvider {
    let repository: any NutritionRepository

    init(repository: any NutritionRepository) {
        self.repository = repository
    }

    func search(_ request: NutritionResolutionRequest) async throws -> RemoteNutritionResponse {
        try Task.checkCancellation()
        let query = NutritionSearchQuery(
            candidateID: request.candidateID,
            originalName: request.originalName,
            name: request.name,
            searchTerms: request.searchTerms,
            category: request.category,
            preparation: request.preparation,
            majorIngredients: request.majorIngredients,
            portion: request.portion
        )
        do {
            let result = try await repository.search(query)
            try Task.checkCancellation()
            return RemoteNutritionResponse(matches: result.candidates.map { candidate in
                RemoteNutritionMatch(
                    candidate: candidate,
                    kind: matchKind(candidate, disposition: result.disposition),
                    missingModifiers: candidate.missingModifiers
                )
            })
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as MFDSAnalysisError {
            throw map(error)
        } catch {
            throw RemoteNutritionProviderError.network
        }
    }

    private func matchKind(
        _ candidate: NutritionMatchCandidate,
        disposition: NutritionSearchDisposition
    ) -> RemoteNutritionMatchKind {
        if candidate.querySpecificity == .genericFallback { return .genericFallback }
        if disposition == .selectionRequired { return .modifierLoss }
        if candidate.querySpecificity == .modifierReduced || !candidate.missingModifiers.isEmpty {
            return .modifierLoss
        }
        return .exact
    }

    private func map(_ error: MFDSAnalysisError) -> RemoteNutritionProviderError {
        switch error {
        case .missingAPIKey, .invalidConfiguration, .authentication:
            .configuration
        case .decoding, .invalidResponse, .apiResult, .noUsableNutrition:
            .decoding
        case .timeout:
            .timedOut
        case .offline, .rateLimited, .client, .server:
            .network
        }
    }
}

typealias MFDSRemoteNutritionProvider = MFDSRemoteNutritionProviderV2
