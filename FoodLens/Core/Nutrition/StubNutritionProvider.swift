import Foundation

actor StubNutritionProvider: RemoteNutritionProvider {
    enum Behavior: Sendable {
        case response(RemoteNutritionResponse)
        case failure(RemoteNutritionProviderError)
        case suspended(RemoteNutritionResponse)
        case nonCooperative(RemoteNutritionResponse)
    }

    private struct Waiting {
        let response: RemoteNutritionResponse
        let cooperativeCancellation: Bool
        let continuation: CheckedContinuation<RemoteNutritionResponse, Error>
    }

    private enum WaiterState {
        case notRegistered(response: RemoteNutritionResponse, cooperativeCancellation: Bool)
        case waiting(Waiting)
        case completed
        case cancelled
    }

    private var behaviors: [String: Behavior]
    private let defaultBehavior: Behavior
    private var waiterStates: [UUID: WaiterState] = [:]
    private(set) var callCount = 0
    private(set) var activeCallCount = 0
    private(set) var maximumActiveCallCount = 0

    init(
        behaviors: [String: Behavior] = [:],
        defaultBehavior: Behavior = .response(.empty)
    ) {
        self.behaviors = behaviors.reduce(into: [:]) {
            $0[LocalNutritionCatalog.normalizedKey($1.key)] = $1.value
        }
        self.defaultBehavior = defaultBehavior
    }

    func search(_ request: NutritionResolutionRequest) async throws -> RemoteNutritionResponse {
        callCount += 1
        activeCallCount += 1
        maximumActiveCallCount = max(maximumActiveCallCount, activeCallCount)
        let behavior = behaviors[LocalNutritionCatalog.normalizedKey(request.name)] ?? defaultBehavior
        switch behavior {
        case .response(let response):
            activeCallCount -= 1
            return response
        case .failure(let error):
            activeCallCount -= 1
            throw error
        case .suspended(let response):
            return try await suspend(response, cooperativeCancellation: true)
        case .nonCooperative(let response):
            return try await suspend(response, cooperativeCancellation: false)
        }
    }

    func releaseAll() {
        let tokens = Array(waiterStates.keys)
        for token in tokens { complete(token) }
    }

    func snapshot() -> (calls: Int, active: Int, maximumActive: Int, waiters: Int) {
        (callCount, activeCallCount, maximumActiveCallCount, waiterStates.count)
    }

    private func suspend(
        _ response: RemoteNutritionResponse,
        cooperativeCancellation: Bool
    ) async throws -> RemoteNutritionResponse {
        let token = UUID()
        waiterStates[token] = .notRegistered(
            response: response,
            cooperativeCancellation: cooperativeCancellation
        )
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                register(token, continuation: continuation)
            }
        } onCancel: {
            Task { await self.cancel(token) }
        }
    }

    private func register(
        _ token: UUID,
        continuation: CheckedContinuation<RemoteNutritionResponse, Error>
    ) {
        switch waiterStates[token] {
        case .notRegistered(let response, let cooperativeCancellation):
            waiterStates[token] = .waiting(Waiting(
                response: response,
                cooperativeCancellation: cooperativeCancellation,
                continuation: continuation
            ))
        case .cancelled:
            waiterStates.removeValue(forKey: token)
            continuation.resume(throwing: CancellationError())
        case .waiting, .completed, .none:
            continuation.resume(throwing: CancellationError())
        }
    }

    private func complete(_ token: UUID) {
        guard case .waiting(let waiter) = waiterStates[token] else { return }
        waiterStates[token] = .completed
        waiterStates.removeValue(forKey: token)
        activeCallCount = max(activeCallCount - 1, 0)
        waiter.continuation.resume(returning: waiter.response)
    }

    private func cancel(_ token: UUID) {
        switch waiterStates[token] {
        case .notRegistered(_, let cooperativeCancellation) where cooperativeCancellation:
            waiterStates[token] = .cancelled
            activeCallCount = max(activeCallCount - 1, 0)
        case .waiting(let waiter) where waiter.cooperativeCancellation:
            waiterStates[token] = .cancelled
            waiterStates.removeValue(forKey: token)
            activeCallCount = max(activeCallCount - 1, 0)
            waiter.continuation.resume(throwing: CancellationError())
        case .notRegistered, .waiting, .completed, .cancelled, .none:
            return
        }
    }
}
