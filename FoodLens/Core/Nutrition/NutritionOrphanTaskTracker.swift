import Foundation

actor NutritionOrphanTaskTracker {
    struct Snapshot: Equatable, Sendable {
        let reservedTasks: Int
        let tombstoneTasks: Int
        let maximumTasks: Int
    }

    private enum Slot {
        case reserved(key: NutritionInFlightKey)
        case tombstone(key: NutritionInFlightKey, task: Task<Void, Never>)

        var key: NutritionInFlightKey {
            switch self {
            case .reserved(let key), .tombstone(let key, _): key
            }
        }

        var isTombstone: Bool {
            if case .tombstone = self { return true }
            return false
        }
    }

    let maximumTasks: Int
    private var slots: [UUID: Slot] = [:]

    init(maximumTasks: Int = 4) {
        self.maximumTasks = max(maximumTasks, 1)
    }

    func reserve(token: UUID, key: NutritionInFlightKey) -> Bool {
        guard slots[token] == nil,
              slots.count < maximumTasks,
              !slots.values.contains(where: { $0.key == key }) else {
            return false
        }
        slots[token] = .reserved(key: key)
        return true
    }

    func adopt(
        token: UUID,
        key: NutritionInFlightKey,
        task: Task<Void, Never>
    ) {
        guard case .reserved(let registeredKey) = slots[token], registeredKey == key else {
            return
        }
        slots[token] = .tombstone(key: key, task: task)
    }

    func release(token: UUID) {
        slots.removeValue(forKey: token)
    }

    func snapshot() -> Snapshot {
        Snapshot(
            reservedTasks: slots.count,
            tombstoneTasks: slots.values.filter(\.isTombstone).count,
            maximumTasks: maximumTasks
        )
    }
}
