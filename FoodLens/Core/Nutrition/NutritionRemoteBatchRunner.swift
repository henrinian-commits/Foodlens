import Foundation

actor NutritionRemoteBatchRunner {
    typealias Resolver = @Sendable (NutritionResolutionRequest) async -> CandidateNutritionResolution

    private let requests: [NutritionResolutionRequest]
    private let maximumConcurrency: Int
    private let clock: any NutritionPipelineClock
    private let batchDeadline: TimeInterval
    private let resolver: Resolver
    private var nextIndex = 0
    private var results: [UUID: CandidateNutritionResolution] = [:]
    private var workers: [UUID: Task<Void, Never>] = [:]
    private var deadlineTask: Task<Void, Never>?
    private var continuation: CheckedContinuation<[CandidateNutritionResolution], Never>?
    private var isClosed = false

    init(
        requests: [NutritionResolutionRequest],
        maximumConcurrency: Int,
        clock: any NutritionPipelineClock,
        batchDeadline: TimeInterval,
        resolver: @escaping Resolver
    ) {
        self.requests = requests
        self.maximumConcurrency = maximumConcurrency
        self.clock = clock
        self.batchDeadline = batchDeadline
        self.resolver = resolver
    }

    func run() async -> [CandidateNutritionResolution] {
        await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                begin(continuation)
            }
        } onCancel: {
            Task { await self.cancel() }
        }
    }

    private func begin(
        _ continuation: CheckedContinuation<[CandidateNutritionResolution], Never>
    ) {
        guard !requests.isEmpty else {
            continuation.resume(returning: [])
            return
        }
        self.continuation = continuation
        let workerCount = min(maximumConcurrency, requests.count)
        for _ in 0..<workerCount {
            let token = UUID()
            let task = Task<Void, Never> { [weak self] in
                guard let self else { return }
                await self.work(token: token)
            }
            workers[token] = task
        }
        let runID = requests[0].runID
        deadlineTask = Task { [weak self, clock, batchDeadline] in
            do {
                try await clock.waitForDeadline(scope: .batch(runID), seconds: batchDeadline)
                await self?.timeout()
            } catch {
                return
            }
        }
    }

    private func work(token: UUID) async {
        while !Task.isCancelled, let request = nextRequest() {
            let resolution = await resolver(request)
            record(resolution)
        }
        workerFinished(token)
    }

    private func nextRequest() -> NutritionResolutionRequest? {
        guard !isClosed, nextIndex < requests.count else { return nil }
        defer { nextIndex += 1 }
        return requests[nextIndex]
    }

    private func record(_ resolution: CandidateNutritionResolution) {
        guard !isClosed, results[resolution.candidateID] == nil else { return }
        results[resolution.candidateID] = resolution
        if results.count == requests.count {
            finish(unfinishedState: nil)
        }
    }

    private func timeout() {
        finish(unfinishedState: .failed, failure: NutritionResolutionFailure(
            kind: .batchTimeout,
            code: "batch_timeout"
        ))
    }

    private func cancel() {
        finish(unfinishedState: .cancelled, failure: NutritionResolutionFailure(
            kind: .cancelled,
            code: "cancelled"
        ))
    }

    private func finish(
        unfinishedState: NutritionV2ResolutionState?,
        failure: NutritionResolutionFailure? = nil
    ) {
        guard !isClosed else { return }
        isClosed = true
        deadlineTask?.cancel()
        deadlineTask = nil
        for worker in workers.values { worker.cancel() }
        if let unfinishedState {
            for request in requests where results[request.candidateID] == nil {
                results[request.candidateID] = CandidateNutritionResolution(
                    request: request,
                    state: unfinishedState,
                    failure: failure
                )
            }
        }
        let output = requests.compactMap { results[$0.candidateID] }
        continuation?.resume(returning: output)
        continuation = nil
    }

    private func workerFinished(_ token: UUID) {
        workers.removeValue(forKey: token)
    }
}
