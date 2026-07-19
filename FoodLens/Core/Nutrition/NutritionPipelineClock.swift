import Foundation

enum NutritionDeadlineScope: Hashable, Sendable {
    case candidate(UUID)
    case batch(UUID)
}

enum NutritionDeadlineError: Error, Equatable, Sendable {
    case timedOut
}

protocol NutritionPipelineClock: Sendable {
    func waitForDeadline(
        scope: NutritionDeadlineScope,
        seconds: TimeInterval
    ) async throws
}

struct ContinuousNutritionPipelineClock: NutritionPipelineClock {
    func waitForDeadline(
        scope: NutritionDeadlineScope,
        seconds: TimeInterval
    ) async throws {
        try await Task.sleep(for: .seconds(seconds))
    }
}

actor StubNutritionPipelineClock: NutritionPipelineClock {
    private struct Waiter {
        let scope: NutritionDeadlineScope
        let continuation: CheckedContinuation<Void, Error>
    }

    private let timedOutScopes: Set<NutritionDeadlineScope>
    private let timesOutAllBatches: Bool
    private var waiters: [UUID: Waiter] = [:]

    init(
        timedOutScopes: Set<NutritionDeadlineScope> = [],
        timesOutAllBatches: Bool = false
    ) {
        self.timedOutScopes = timedOutScopes
        self.timesOutAllBatches = timesOutAllBatches
    }

    func waitForDeadline(
        scope: NutritionDeadlineScope,
        seconds: TimeInterval
    ) async throws {
        if timedOutScopes.contains(scope) || (timesOutAllBatches && scope.isBatch) {
            return
        }
        let token = UUID()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                waiters[token] = Waiter(scope: scope, continuation: continuation)
            }
        } onCancel: {
            Task { await self.cancel(token) }
        }
    }

    func expire(_ scope: NutritionDeadlineScope) {
        let tokens = waiters.compactMap { $0.value.scope == scope ? $0.key : nil }
        for token in tokens { resume(token) }
    }

    func expireAllBatches() {
        let tokens = waiters.compactMap { $0.value.scope.isBatch ? $0.key : nil }
        for token in tokens { resume(token) }
    }

    func snapshotWaiterCount() -> Int {
        waiters.count
    }

    func waiterCount(for scope: NutritionDeadlineScope) -> Int {
        waiters.values.filter { $0.scope == scope }.count
    }

    private func resume(_ token: UUID) {
        guard let waiter = waiters.removeValue(forKey: token) else { return }
        waiter.continuation.resume()
    }

    private func cancel(_ token: UUID) {
        guard let waiter = waiters.removeValue(forKey: token) else { return }
        waiter.continuation.resume(throwing: CancellationError())
    }
}

private extension NutritionDeadlineScope {
    var isBatch: Bool {
        if case .batch = self { return true }
        return false
    }
}
