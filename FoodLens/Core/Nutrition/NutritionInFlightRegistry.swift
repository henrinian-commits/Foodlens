import Foundation
import OSLog

struct NutritionInFlightKey: Hashable, Sendable {
    let searchIdentity: String
    let unit: PortionUnit

    init(request: NutritionResolutionRequest) {
        searchIdentity = request.remoteIdentity
        unit = request.portion.unit
    }
}

actor NutritionInFlightRegistry {
    struct Snapshot: Equatable, Sendable {
        let entries: Int
        let waiters: Int
        let pendingKeys: Int
        let activeSlots: Int

        init(
            entries: Int,
            waiters: Int,
            pendingKeys: Int = 0,
            activeSlots: Int = 0
        ) {
            self.entries = entries
            self.waiters = waiters
            self.pendingKeys = pendingKeys
            self.activeSlots = activeSlots
        }
    }

    private struct Waiter {
        let generationID: UUID
        let runID: UUID
        let continuation: CheckedContinuation<RemoteNutritionResponse, Error>
        let deadlineTask: Task<Void, Never>
    }

    private struct Entry {
        let token: UUID
        let request: NutritionResolutionRequest
        let provider: any RemoteNutritionProvider
        var providerTask: Task<Void, Never>?
        var waiters: [UUID: Waiter]
    }

    private let maximumProviderConcurrency: Int
    private let orphanTracker: NutritionOrphanTaskTracker
    private var entries: [NutritionInFlightKey: Entry] = [:]
    private var pendingKeys: [NutritionInFlightKey] = []
    private var activeProviderCount = 0

    init(
        maximumProviderConcurrency: Int = 2,
        orphanTracker: NutritionOrphanTaskTracker = NutritionOrphanTaskTracker()
    ) {
        self.maximumProviderConcurrency = min(max(maximumProviderConcurrency, 1), 2)
        self.orphanTracker = orphanTracker
    }

    func response(
        for request: NutritionResolutionRequest,
        provider: any RemoteNutritionProvider,
        clock: any NutritionPipelineClock,
        deadline: TimeInterval
    ) async throws -> RemoteNutritionResponse {
        let key = NutritionInFlightKey(request: request)
        let coalesced = try await prepareEntry(key: key, request: request, provider: provider)
        log(request: request, phase: "remote_start", coalesced: coalesced)
        let waiterID = UUID()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                register(
                    waiterID: waiterID,
                    continuation: continuation,
                    key: key,
                    request: request,
                    clock: clock,
                    deadline: deadline
                )
            }
        } onCancel: {
            Task { await self.cancelWaiter(waiterID, key: key) }
        }
    }

    func cancel(generationID: UUID, runID: UUID) async {
        let targets: [(NutritionInFlightKey, UUID)] = entries.flatMap { key, entry in
            entry.waiters.compactMap { waiterID, waiter in
                waiter.generationID == generationID && waiter.runID == runID
                    ? (key, waiterID)
                    : nil
            }
        }
        for (key, waiterID) in targets {
            await removeWaiter(
                waiterID,
                key: key,
                result: .failure(CancellationError())
            )
        }
    }

    func snapshot() -> Snapshot {
        Snapshot(
            entries: entries.count,
            waiters: entries.values.reduce(0) { $0 + $1.waiters.count },
            pendingKeys: pendingKeys.count,
            activeSlots: activeProviderCount
        )
    }

    func tombstoneSnapshot() async -> NutritionOrphanTaskTracker.Snapshot {
        await orphanTracker.snapshot()
    }

    private func prepareEntry(
        key: NutritionInFlightKey,
        request: NutritionResolutionRequest,
        provider: any RemoteNutritionProvider
    ) async throws -> Bool {
        if entries[key] != nil { return true }
        let token = UUID()
        guard await orphanTracker.reserve(token: token, key: key) else {
            throw RemoteNutritionProviderError.resourceUnavailable
        }
        guard entries[key] == nil else {
            await orphanTracker.release(token: token)
            return true
        }
        entries[key] = Entry(
            token: token,
            request: request,
            provider: provider,
            providerTask: nil,
            waiters: [:]
        )
        pendingKeys.append(key)
        return false
    }

    private func register(
        waiterID: UUID,
        continuation: CheckedContinuation<RemoteNutritionResponse, Error>,
        key: NutritionInFlightKey,
        request: NutritionResolutionRequest,
        clock: any NutritionPipelineClock,
        deadline: TimeInterval
    ) {
        guard entries[key] != nil else {
            continuation.resume(throwing: RemoteNutritionProviderError.resourceUnavailable)
            return
        }
        let deadlineTask = Task { [weak self] in
            do {
                try await clock.waitForDeadline(
                    scope: .candidate(request.candidateID),
                    seconds: deadline
                )
                await self?.timeoutWaiter(waiterID, key: key)
            } catch {
                return
            }
        }
        entries[key]?.waiters[waiterID] = Waiter(
            generationID: request.generationID,
            runID: request.runID,
            continuation: continuation,
            deadlineTask: deadlineTask
        )
        startPendingProviders()
    }

    private func startPendingProviders() {
        while activeProviderCount < maximumProviderConcurrency, !pendingKeys.isEmpty {
            let key = pendingKeys.removeFirst()
            guard var entry = entries[key], entry.providerTask == nil else { continue }
            guard !entry.waiters.isEmpty else { continue }
            activeProviderCount += 1
            let token = entry.token
            let request = entry.request
            let provider = entry.provider
            let tracker = orphanTracker
            let providerTask = Task {
                let result: Result<RemoteNutritionResponse, Error>
                do {
                    result = .success(try await provider.search(request))
                } catch {
                    result = .failure(error)
                }
                await tracker.release(token: token)
                self.complete(key: key, token: token, result: result)
            }
            entry.providerTask = providerTask
            entries[key] = entry
        }
    }

    private func complete(
        key: NutritionInFlightKey,
        token: UUID,
        result: Result<RemoteNutritionResponse, Error>
    ) {
        guard let entry = entries[key], entry.token == token else { return }
        log(request: entry.request, phase: "remote_end", coalesced: entry.waiters.count > 1)
        entries.removeValue(forKey: key)
        removePendingKey(key)
        activeProviderCount = max(activeProviderCount - 1, 0)
        for waiter in entry.waiters.values {
            waiter.deadlineTask.cancel()
            waiter.continuation.resume(with: result)
        }
        startPendingProviders()
    }

    private func timeoutWaiter(_ waiterID: UUID, key: NutritionInFlightKey) async {
        await removeWaiter(
            waiterID,
            key: key,
            result: .failure(NutritionDeadlineError.timedOut)
        )
    }

    private func cancelWaiter(_ waiterID: UUID, key: NutritionInFlightKey) async {
        await removeWaiter(waiterID, key: key, result: .failure(CancellationError()))
    }

    private func removeWaiter(
        _ waiterID: UUID,
        key: NutritionInFlightKey,
        result: Result<RemoteNutritionResponse, Error>
    ) async {
        guard var entry = entries[key], let waiter = entry.waiters.removeValue(forKey: waiterID) else {
            return
        }
        waiter.deadlineTask.cancel()
        if entry.waiters.isEmpty {
            await detach(entry: entry, key: key)
        } else {
            entries[key] = entry
        }
        waiter.continuation.resume(with: result)
    }

    private func detach(entry: Entry, key: NutritionInFlightKey) async {
        entries.removeValue(forKey: key)
        removePendingKey(key)
        if let providerTask = entry.providerTask {
            activeProviderCount = max(activeProviderCount - 1, 0)
            providerTask.cancel()
            await orphanTracker.adopt(token: entry.token, key: key, task: providerTask)
        } else {
            await orphanTracker.release(token: entry.token)
        }
        startPendingProviders()
    }

    private func removePendingKey(_ key: NutritionInFlightKey) {
        pendingKeys.removeAll { $0 == key }
    }

    private func log(
        request: NutritionResolutionRequest,
        phase: String,
        coalesced: Bool
    ) {
#if DEBUG
        let generation = String(request.generationID.uuidString.prefix(8))
        let run = String(request.runID.uuidString.prefix(8))
        let candidate = String(request.candidateID.uuidString.prefix(8))
        Logger(
            subsystem: "com.test.FoodLens",
            category: "NutritionPipelineV2Registry"
        ).info(
            "\(phase, privacy: .public) generation=\(generation, privacy: .public) run=\(run, privacy: .public) candidate=\(candidate, privacy: .public) revision=\(request.revision) coalesced=\(coalesced)"
        )
#endif
    }
}
