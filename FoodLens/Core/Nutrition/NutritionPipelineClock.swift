import Foundation

enum NutritionDeadlineScope: Hashable, Sendable {
    case candidate(UUID)
    case batch(UUID)
}

enum NutritionDeadlineError: Error, Equatable, Sendable {
    case timedOut
}

protocol NutritionPipelineClock: Sendable {
    func withDeadline<Value: Sendable>(
        scope: NutritionDeadlineScope,
        seconds: TimeInterval,
        operation: @escaping @Sendable () async throws -> Value
    ) async throws -> Value
}

struct ContinuousNutritionPipelineClock: NutritionPipelineClock {
    func withDeadline<Value: Sendable>(
        scope: NutritionDeadlineScope,
        seconds: TimeInterval,
        operation: @escaping @Sendable () async throws -> Value
    ) async throws -> Value {
        try await withThrowingTaskGroup(of: Value.self) { group in
            group.addTask { try await operation() }
            group.addTask {
                try await Task.sleep(for: .seconds(seconds))
                throw NutritionDeadlineError.timedOut
            }
            guard let first = try await group.next() else {
                throw CancellationError()
            }
            group.cancelAll()
            return first
        }
    }
}

struct StubNutritionPipelineClock: NutritionPipelineClock {
    let timedOutScopes: Set<NutritionDeadlineScope>
    let timesOutAllBatches: Bool

    init(
        timedOutScopes: Set<NutritionDeadlineScope> = [],
        timesOutAllBatches: Bool = false
    ) {
        self.timedOutScopes = timedOutScopes
        self.timesOutAllBatches = timesOutAllBatches
    }

    func withDeadline<Value: Sendable>(
        scope: NutritionDeadlineScope,
        seconds: TimeInterval,
        operation: @escaping @Sendable () async throws -> Value
    ) async throws -> Value {
        let batchTimedOut: Bool
        if case .batch = scope { batchTimedOut = timesOutAllBatches } else { batchTimedOut = false }
        guard !timedOutScopes.contains(scope), !batchTimedOut else {
            throw NutritionDeadlineError.timedOut
        }
        return try await operation()
    }
}
