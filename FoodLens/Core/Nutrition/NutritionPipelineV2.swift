import Foundation

protocol NutritionBatchResolver: Sendable {
    func resolve(
        candidates: [FoodCandidate],
        generationID: UUID,
        runID: UUID,
        revisions: [UUID: Int]
    ) async -> [CandidateNutritionResolution]

    func cancelInFlight(generationID: UUID, runID: UUID) async
}

extension NutritionBatchResolver {
    func cancelInFlight(generationID: UUID, runID: UUID) async {}
}

struct NutritionPipelineV2: NutritionBatchResolver, Sendable {
    let catalogAvailability: LocalNutritionCatalogAvailability
    let remoteProvider: (any RemoteNutritionProvider)?
    let clock: any NutritionPipelineClock
    let candidateDeadline: TimeInterval
    let batchDeadline: TimeInterval
    let maximumRemoteConcurrency: Int
    let inFlightRegistry: NutritionInFlightRegistry
    let now: @Sendable () -> Date

    init(
        catalog: LocalNutritionCatalog,
        remoteProvider: any RemoteNutritionProvider,
        clock: any NutritionPipelineClock = ContinuousNutritionPipelineClock(),
        candidateDeadline: TimeInterval = 10,
        batchDeadline: TimeInterval = 15,
        maximumRemoteConcurrency: Int = 2,
        inFlightRegistry: NutritionInFlightRegistry = NutritionInFlightRegistry(),
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.init(
            catalogAvailability: .available(catalog),
            remoteProvider: remoteProvider,
            clock: clock,
            candidateDeadline: candidateDeadline,
            batchDeadline: batchDeadline,
            maximumRemoteConcurrency: maximumRemoteConcurrency,
            inFlightRegistry: inFlightRegistry,
            now: now
        )
    }

    init(
        catalogAvailability: LocalNutritionCatalogAvailability,
        remoteProvider: (any RemoteNutritionProvider)?,
        clock: any NutritionPipelineClock = ContinuousNutritionPipelineClock(),
        candidateDeadline: TimeInterval = 10,
        batchDeadline: TimeInterval = 15,
        maximumRemoteConcurrency: Int = 2,
        inFlightRegistry: NutritionInFlightRegistry = NutritionInFlightRegistry(),
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.catalogAvailability = catalogAvailability
        self.remoteProvider = remoteProvider
        self.clock = clock
        self.candidateDeadline = candidateDeadline
        self.batchDeadline = batchDeadline
        self.maximumRemoteConcurrency = min(max(maximumRemoteConcurrency, 1), 2)
        self.inFlightRegistry = inFlightRegistry
        self.now = now
    }

    func resolve(
        candidates: [FoodCandidate],
        generationID: UUID
    ) async -> [CandidateNutritionResolution] {
        await resolve(
            candidates: candidates,
            generationID: generationID,
            runID: UUID(),
            revisions: [:]
        )
    }

    func resolve(
        candidates: [FoodCandidate],
        generationID: UUID,
        runID: UUID,
        revisions: [UUID: Int]
    ) async -> [CandidateNutritionResolution] {
        var seenCandidates = Set<UUID>()
        let requests = candidates.filter { seenCandidates.insert($0.id).inserted }.map {
            NutritionResolutionRequest(
                candidate: $0,
                generationID: generationID,
                runID: runID,
                revision: revisions[$0.id, default: 0]
            )
        }
        var finalByID: [UUID: CandidateNutritionResolution] = [:]
        var remoteRequests: [NutritionResolutionRequest] = []

        for request in requests {
            guard isValid(request.portion) else {
                finalByID[request.candidateID] = failed(
                    request,
                    kind: .invalidInput,
                    code: "invalid_portion"
                )
                continue
            }
            switch catalogAvailability {
            case .available(let catalog):
                switch catalog.lookup(request) {
                case .resolved(let record):
                    finalByID[request.candidateID] = localResolution(record, request: request)
                case .unitMismatch:
                    finalByID[request.candidateID] = CandidateNutritionResolution(
                        request: request,
                        state: .unitMismatch
                    )
                case .miss:
                    enqueueRemoteOrConfiguration(request, into: &remoteRequests, finals: &finalByID)
                }
            case .unavailable:
                enqueueRemoteOrConfiguration(request, into: &remoteRequests, finals: &finalByID)
            }
        }

        if !remoteRequests.isEmpty {
            let uniqueRemote = deduplicated(remoteRequests)
            let runner = NutritionRemoteBatchRunner(
                requests: uniqueRemote,
                maximumConcurrency: maximumRemoteConcurrency,
                clock: clock,
                batchDeadline: batchDeadline
            ) { request in
                await resolveRemote(request)
            }
            let remote = await runner.run()
            if remote.contains(where: { resolution in
                resolution.failure?.kind == .batchTimeout || resolution.state == .cancelled
            }) {
                await inFlightRegistry.cancel(generationID: generationID, runID: runID)
            }
            for resolution in remote { finalByID[resolution.candidateID] = resolution }
        }

        return requests.map { request in
            let value = finalByID[request.candidateID] ?? failed(
                request,
                kind: Task.isCancelled ? .cancelled : .unknown,
                code: Task.isCancelled ? "cancelled" : "missing_final_state",
                state: Task.isCancelled ? .cancelled : .failed
            )
            guard value.state.isFinal else {
                return failed(request, kind: .unknown, code: "non_final_state")
            }
            return value
        }
    }

    func cancelInFlight(generationID: UUID, runID: UUID) async {
        await inFlightRegistry.cancel(generationID: generationID, runID: runID)
    }

    func inFlightSnapshot() async -> NutritionInFlightRegistry.Snapshot {
        await inFlightRegistry.snapshot()
    }

    func tombstoneSnapshot() async -> NutritionOrphanTaskTracker.Snapshot {
        await inFlightRegistry.tombstoneSnapshot()
    }

    private func resolveRemote(
        _ request: NutritionResolutionRequest
    ) async -> CandidateNutritionResolution {
        guard let remoteProvider else {
            return failed(request, kind: .configuration, code: "remote_unavailable")
        }
        do {
            let response = try await inFlightRegistry.response(
                for: request,
                provider: remoteProvider,
                clock: clock,
                deadline: candidateDeadline
            )
            try Task.checkCancellation()
            return classify(response, request: request)
        } catch is CancellationError {
            return failed(request, kind: .cancelled, code: "cancelled", state: .cancelled)
        } catch is NutritionDeadlineError {
            return failed(request, kind: .candidateTimeout, code: "candidate_timeout")
        } catch let error as RemoteNutritionProviderError {
            return providerFailure(error, request: request)
        } catch {
            return failed(request, kind: .network, code: "remote_error")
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
        return calculatedResolution(selected.candidate, request: request, method: .automaticRemote)
    }

    func localResolution(
        _ record: LocalNutritionCatalog.Record,
        request: NutritionResolutionRequest
    ) -> CandidateNutritionResolution {
        let candidate = NutritionMatchCandidate(
            id: record.sourceID,
            foodName: record.canonicalName,
            representativeName: record.canonicalName,
            category: record.category,
            dataGroup: "local_catalog",
            dataClass: "official_reference",
            makerName: "",
            sourceName: record.sourceName,
            sourceCode: "seed",
            basis: NutritionBasis(amount: record.basisAmount, unit: record.basisUnit),
            nutritionPerBasis: record.nutrition,
            servingReference: "",
            foodWeight: "",
            dataDate: record.dataVersion,
            score: 100,
            reasons: [.exactName, .validBasis],
            matchedQuery: record.canonicalID
        )
        return calculatedResolution(
            candidate,
            request: request,
            method: .automaticLocal,
            canonicalID: record.canonicalID,
            dataVersion: record.dataVersion
        )
    }
}

extension NutritionPipelineV2 {
    typealias NutritionResolutionState = NutritionV2ResolutionState
}
