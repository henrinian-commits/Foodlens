import Foundation

actor StubNutritionProvider: RemoteNutritionProvider {
    enum Behavior: Sendable {
        case response(RemoteNutritionResponse)
        case failure(RemoteNutritionProviderError)
        case suspended(RemoteNutritionResponse)
    }

    private struct Waiter {
        let response: RemoteNutritionResponse
        let continuation: CheckedContinuation<RemoteNutritionResponse, Error>
    }

    private var behaviors: [String: Behavior]
    private let defaultBehavior: Behavior
    private var waiters: [UUID: Waiter] = [:]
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
            let token = UUID()
            return try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { continuation in
                    waiters[token] = Waiter(response: response, continuation: continuation)
                }
            } onCancel: {
                Task { await self.cancelWaiter(token) }
            }
        }
    }

    func releaseAll() {
        let pending = waiters.values
        waiters.removeAll()
        activeCallCount = max(activeCallCount - pending.count, 0)
        for waiter in pending { waiter.continuation.resume(returning: waiter.response) }
    }

    func snapshot() -> (calls: Int, active: Int, maximumActive: Int) {
        (callCount, activeCallCount, maximumActiveCallCount)
    }

    private func cancelWaiter(_ token: UUID) {
        guard let waiter = waiters.removeValue(forKey: token) else { return }
        activeCallCount = max(activeCallCount - 1, 0)
        waiter.continuation.resume(throwing: CancellationError())
    }
}
