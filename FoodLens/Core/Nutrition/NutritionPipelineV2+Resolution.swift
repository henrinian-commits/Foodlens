import Foundation
import OSLog

extension NutritionPipelineV2 {
    func localPreflight(
        _ request: NutritionResolutionRequest
    ) -> CandidateNutritionResolution? {
        guard isValid(request.portion) else {
            return failed(request, kind: .invalidInput, code: "invalid_portion")
        }
        switch catalogAvailability {
        case .available(let catalog):
            switch catalog.lookup(request) {
            case .resolved(let record):
                return localResolution(record, request: request)
            case .unitMismatch:
                return CandidateNutritionResolution(request: request, state: .unitMismatch)
            case .miss:
                break
            }
        case .unavailable:
            break
        }
        guard remoteProvider == nil else { return nil }
        return failed(request, kind: .configuration, code: "remote_unavailable")
    }

    static func production(
        remoteProvider: (any RemoteNutritionProvider)?,
        bundle: Bundle? = nil,
        clock: any NutritionPipelineClock = ContinuousNutritionPipelineClock(),
        inFlightRegistry: NutritionInFlightRegistry = NutritionInFlightRegistry()
    ) -> NutritionPipelineV2 {
        let availability = LocalNutritionCatalogLoader.bundled(bundle: bundle)
#if DEBUG
        if case .unavailable(let error) = availability {
            Logger(
                subsystem: "com.test.FoodLens",
                category: "NutritionPipelineV2"
            ).error("local_catalog_unavailable type=\(error.logCode, privacy: .public)")
        }
#endif
        return NutritionPipelineV2(
            catalogAvailability: availability,
            remoteProvider: remoteProvider,
            clock: clock,
            inFlightRegistry: inFlightRegistry
        )
    }

    func calculatedResolution(
        _ candidate: NutritionMatchCandidate,
        request: NutritionResolutionRequest,
        method: NutritionV2ResolutionMethod,
        canonicalID: String? = nil,
        dataVersion: String? = nil
    ) -> CandidateNutritionResolution {
        do {
            let calculated = try NutritionCalculator().calculate(
                candidate: candidate,
                portion: request.portion
            )
            let isLocal = method == .automaticLocal
            let metadata = NutritionV2SourceMetadata(
                sourceKind: isLocal ? .seed : .mfds,
                sourceID: candidate.id,
                officialFoodName: candidate.foodName,
                sourceDisplayName: candidate.sourceName,
                basis: candidate.basis,
                basisNutrition: candidate.nutritionPerBasis,
                matchedQuery: candidate.matchedQuery.isEmpty ? request.name : candidate.matchedQuery,
                canonicalID: canonicalID,
                resolutionMethod: method,
                resolvedAt: now(),
                dataVersion: dataVersion ?? (candidate.dataDate.isEmpty ? "mfds-live" : candidate.dataDate)
            )
            return CandidateNutritionResolution(
                request: request,
                state: .resolved,
                calculatedNutrition: calculated,
                sourceMetadata: metadata,
                candidates: [candidate]
            )
        } catch NutritionScalingError.unitMismatch {
            return CandidateNutritionResolution(
                request: request,
                state: .unitMismatch,
                candidates: [candidate]
            )
        } catch {
            return failed(request, kind: .invalidInput, code: "invalid_nutrition_input")
        }
    }

    func providerFailure(
        _ error: RemoteNutritionProviderError,
        request: NutritionResolutionRequest
    ) -> CandidateNutritionResolution {
        switch error {
        case .configuration:
            failed(request, kind: .configuration, code: "configuration")
        case .network, .unavailable:
            failed(request, kind: .network, code: "network")
        case .decoding:
            failed(request, kind: .decoding, code: "decoding")
        case .timedOut:
            failed(request, kind: .candidateTimeout, code: "provider_timeout")
        case .resourceUnavailable:
            failed(request, kind: .resourceUnavailable, code: "resource_unavailable")
        }
    }

    func failed(
        _ request: NutritionResolutionRequest,
        kind: NutritionResolutionFailureKind,
        code: String,
        state: NutritionV2ResolutionState = .failed
    ) -> CandidateNutritionResolution {
        CandidateNutritionResolution(
            request: request,
            state: state,
            failure: NutritionResolutionFailure(kind: kind, code: code)
        )
    }

    func enqueueRemoteOrConfiguration(
        _ request: NutritionResolutionRequest,
        into remoteRequests: inout [NutritionResolutionRequest],
        finals: inout [UUID: CandidateNutritionResolution]
    ) {
        if remoteProvider != nil {
            remoteRequests.append(request)
        } else {
            finals[request.candidateID] = failed(
                request,
                kind: .configuration,
                code: "remote_unavailable"
            )
        }
    }

    func deduplicated(
        _ requests: [NutritionResolutionRequest]
    ) -> [NutritionResolutionRequest] {
        var seen = Set<String>()
        return requests.filter { seen.insert($0.deduplicationKey).inserted }
    }

    func isValid(_ portion: PortionEstimate) -> Bool {
        let amounts = [portion.estimatedAmount, portion.minimumAmount, portion.maximumAmount]
        return amounts.allSatisfy { $0.isFinite && $0 > 0 }
            && portion.minimumAmount <= portion.estimatedAmount
            && portion.estimatedAmount <= portion.maximumAmount
    }
}
