import Foundation

protocol NutritionBatchResolver: Sendable {
    func resolve(
        candidates: [FoodCandidate],
        generationID: UUID,
        revisions: [UUID: Int]
    ) async -> [CandidateNutritionResolution]
}

struct NutritionPipelineV2: NutritionBatchResolver, Sendable {
    let catalog: LocalNutritionCatalog
    let remoteProvider: any RemoteNutritionProvider
    let clock: any NutritionPipelineClock
    let candidateDeadline: TimeInterval
    let batchDeadline: TimeInterval
    let maximumRemoteConcurrency: Int

    init(
        catalog: LocalNutritionCatalog,
        remoteProvider: any RemoteNutritionProvider,
        clock: any NutritionPipelineClock = ContinuousNutritionPipelineClock(),
        candidateDeadline: TimeInterval = 10,
        batchDeadline: TimeInterval = 15,
        maximumRemoteConcurrency: Int = 2
    ) {
        self.catalog = catalog
        self.remoteProvider = remoteProvider
        self.clock = clock
        self.candidateDeadline = candidateDeadline
        self.batchDeadline = batchDeadline
        self.maximumRemoteConcurrency = min(max(maximumRemoteConcurrency, 1), 2)
    }

    func resolve(
        candidates: [FoodCandidate],
        generationID: UUID
    ) async -> [CandidateNutritionResolution] {
        await resolve(candidates: candidates, generationID: generationID, revisions: [:])
    }

    func resolve(
        candidates: [FoodCandidate],
        generationID: UUID,
        revisions: [UUID: Int]
    ) async -> [CandidateNutritionResolution] {
        let requests = candidates.map {
            NutritionResolutionRequest(
                candidate: $0,
                generationID: generationID,
                revision: revisions[$0.id, default: 0]
            )
        }
        var finalByID: [UUID: CandidateNutritionResolution] = [:]
        var remoteRequests: [NutritionResolutionRequest] = []

        for request in requests {
            switch catalog.lookup(request) {
            case .resolved(let record):
                finalByID[request.candidateID] = localResolution(record, request: request)
            case .unitMismatch:
                finalByID[request.candidateID] = CandidateNutritionResolution(
                    request: request,
                    state: .unitMismatch
                )
            case .miss:
                remoteRequests.append(request)
            }
        }

        let uniqueRemote = deduplicated(remoteRequests)
        do {
            let remote = try await clock.withDeadline(
                scope: .batch(generationID),
                seconds: batchDeadline
            ) {
                await resolveRemoteBatch(uniqueRemote)
            }
            for resolution in remote { finalByID[resolution.candidateID] = resolution }
        } catch is CancellationError {
            for request in uniqueRemote where finalByID[request.candidateID] == nil {
                finalByID[request.candidateID] = CandidateNutritionResolution(
                    request: request,
                    state: .cancelled
                )
            }
        } catch {
            for request in uniqueRemote where finalByID[request.candidateID] == nil {
                finalByID[request.candidateID] = CandidateNutritionResolution(
                    request: request,
                    state: .failed,
                    failureReason: "batch_timeout"
                )
            }
        }

        return requests.map { request in
            let value = finalByID[request.candidateID] ?? CandidateNutritionResolution(
                request: request,
                state: Task.isCancelled ? .cancelled : .failed,
                failureReason: "missing_final_state"
            )
            guard value.state.isFinal else {
                return CandidateNutritionResolution(
                    request: request,
                    state: .failed,
                    failureReason: "non_final_state"
                )
            }
            return value
        }
    }

    private func resolveRemoteBatch(
        _ requests: [NutritionResolutionRequest]
    ) async -> [CandidateNutritionResolution] {
        guard !requests.isEmpty else { return [] }
        let queue = NutritionRemoteRequestQueue(requests: requests)
        return await withTaskGroup(of: [CandidateNutritionResolution].self) { group in
            let workerCount = min(maximumRemoteConcurrency, requests.count)
            for _ in 0..<workerCount {
                group.addTask {
                    var output: [CandidateNutritionResolution] = []
                    while !Task.isCancelled, let request = await queue.next() {
                        output.append(await resolveRemote(request))
                    }
                    return output
                }
            }
            var output: [CandidateNutritionResolution] = []
            for await chunk in group { output.append(contentsOf: chunk) }
            return output
        }
    }

    private func resolveRemote(_ request: NutritionResolutionRequest) async -> CandidateNutritionResolution {
        do {
            let response = try await clock.withDeadline(
                scope: .candidate(request.candidateID),
                seconds: candidateDeadline
            ) {
                try await remoteProvider.search(request)
            }
            try Task.checkCancellation()
            return classify(response, request: request)
        } catch is CancellationError {
            return CandidateNutritionResolution(request: request, state: .cancelled)
        } catch is NutritionDeadlineError {
            return CandidateNutritionResolution(
                request: request,
                state: .failed,
                failureReason: "candidate_timeout"
            )
        } catch {
            return CandidateNutritionResolution(
                request: request,
                state: .failed,
                failureReason: "remote_error"
            )
        }
    }

    private func classify(
        _ response: RemoteNutritionResponse,
        request: NutritionResolutionRequest
    ) -> CandidateNutritionResolution {
        guard !response.matches.isEmpty else {
            return CandidateNutritionResolution(request: request, state: .notFound)
        }
        let compatible = response.matches.filter { $0.candidate.basis.unit == request.portion.unit }
        guard !compatible.isEmpty else {
            return CandidateNutritionResolution(
                request: request,
                state: .unitMismatch,
                candidates: response.matches.map(\.candidate)
            )
        }
        let missing = compatible.reduce(into: Set<String>()) { $0.formUnion($1.missingModifiers) }
        let only = compatible.count == 1 ? compatible[0] : nil
        let canResolve = only?.kind == .exact
            && missing.isEmpty
            && only?.candidate.conflictingModifiers.isEmpty == true
            && only?.candidate.isCommercialProduct == false
        guard canResolve, let selected = only else {
            return CandidateNutritionResolution(
                request: request,
                state: .needsSelection,
                candidates: compatible.map(\.candidate),
                missingModifiers: missing
            )
        }
        do {
            let calculated = try NutritionCalculator().calculate(
                candidate: selected.candidate,
                portion: request.portion
            )
            return CandidateNutritionResolution(
                request: request,
                state: .resolved,
                nutrition: calculated.estimated,
                sourceName: selected.candidate.sourceName,
                sourceID: selected.candidate.id,
                candidates: [selected.candidate]
            )
        } catch {
            return CandidateNutritionResolution(
                request: request,
                state: .unitMismatch,
                candidates: [selected.candidate]
            )
        }
    }

    private func localResolution(
        _ record: LocalNutritionCatalog.Record,
        request: NutritionResolutionRequest
    ) -> CandidateNutritionResolution {
        CandidateNutritionResolution(
            request: request,
            state: .resolved,
            nutrition: record.nutrition.scaled(by: request.portion.estimatedAmount / record.basisAmount),
            sourceName: record.sourceName,
            sourceID: record.sourceID
        )
    }

    private func deduplicated(
        _ requests: [NutritionResolutionRequest]
    ) -> [NutritionResolutionRequest] {
        var seen = Set<String>()
        return requests.filter { seen.insert($0.deduplicationKey).inserted }
    }
}

private actor NutritionRemoteRequestQueue {
    private var requests: [NutritionResolutionRequest]
    private var index = 0

    init(requests: [NutritionResolutionRequest]) {
        self.requests = requests
    }

    func next() -> NutritionResolutionRequest? {
        guard index < requests.count else { return nil }
        defer { index += 1 }
        return requests[index]
    }
}

extension NutritionPipelineV2 {
    typealias NutritionResolutionState = NutritionV2ResolutionState
}
