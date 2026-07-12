import Foundation
import Observation

enum AnalysisState: Equatable {
    case preparing, analyzing, ready, partial, failed(String), cancelled
}

enum AnalysisSaveDestination: Hashable {
    case newMeal
    case existingMeal(UUID)
}

@MainActor
@Observable
final class AnalysisCoordinator {
    private(set) var state: AnalysisState = .preparing
    private(set) var preparedImage: PreparedImage?
    private(set) var candidates: [FoodCandidate] = []
    private(set) var warnings: [AnalysisWarning] = []
    private(set) var isSaving = false
    private(set) var didSave = false
    var invalidCandidateIDs: Set<UUID> = []
    var saveErrorMessage: String?

    private let analyzer: any FoodImageAnalyzer
    private let repository: SwiftDataRepository?
    private var analysisTask: Task<Void, Never>?

    init(image: PreparedImage, analyzer: any FoodImageAnalyzer = MockFoodImageAnalyzer(), repository: SwiftDataRepository?) {
        preparedImage = image
        self.analyzer = analyzer
        self.repository = repository
    }

    var total: NutritionFacts { candidates.reduce(.zero) { $0.adding($1.nutrition) } }
    var canSave: Bool { !candidates.isEmpty && candidates.allSatisfy { $0.validationMessage == nil } && !isSaving }

    func start() {
        guard analysisTask == nil, let image = preparedImage else { return }
        state = .analyzing
        analysisTask = Task { [weak self] in
            guard let self else { return }
            do {
                let result = try await analyzer.analyze(image)
                guard !Task.isCancelled else { return }
                candidates = result.candidates
                warnings = result.warnings
                state = result.isPartial ? .partial : .ready
            } catch is CancellationError {
                state = .cancelled
            } catch {
                state = .failed("사진을 분석하지 못했어요. 다시 시도해 주세요.")
            }
            analysisTask = nil
        }
    }

    func retry() { state = .preparing; start() }
    func cancel() { analysisTask?.cancel(); analysisTask = nil; preparedImage = nil; candidates = []; warnings = []; state = .cancelled }
    func deleteCandidate(id: UUID) { candidates.removeAll { $0.id == id }; invalidCandidateIDs.remove(id) }
    func addCandidate(_ candidate: FoodCandidate) { candidates.append(candidate) }
    func beginManualEntry() { candidates = []; warnings = []; state = .ready }
    func updateCandidate(_ candidate: FoodCandidate) {
        guard let index = candidates.firstIndex(where: { $0.id == candidate.id }) else { return }
        candidates[index] = candidate
        invalidCandidateIDs.remove(candidate.id)
    }

    @discardableResult
    func save(destination: AnalysisSaveDestination, mealType: MealType, eatenAt: Date, existingMeals: [MealEntry]) -> Bool {
        guard !isSaving, !didSave else { return false }
        invalidCandidateIDs = Set(candidates.compactMap { $0.validationMessage == nil ? nil : $0.id })
        guard invalidCandidateIDs.isEmpty, !candidates.isEmpty, let repository else { return false }
        isSaving = true
        defer { isSaving = false }
        do {
            let foods = candidates.map(makeFood)
            switch destination {
            case .newMeal:
                try repository.insertMeal(MealEntry(eatenAt: eatenAt, mealType: mealType,
                    sourceAnalysisID: UUID(), foods: foods))
            case .existingMeal(let id):
                guard let meal = existingMeals.first(where: { $0.id == id }) else { return false }
                try repository.insertFoods(foods, into: meal)
            }
            didSave = true
            preparedImage = nil
            return true
        } catch {
            saveErrorMessage = "분석 결과를 저장하지 못했어요. 다시 시도해 주세요."
            return false
        }
    }

    private func makeFood(_ candidate: FoodCandidate) -> FoodEntry {
        FoodEntry(name: candidate.name, category: candidate.category, preparation: candidate.preparation,
            majorIngredients: candidate.majorIngredients, portion: candidate.portion,
            nutritionSnapshot: candidate.nutrition, nutritionSource: .manual,
            analysisConfidence: candidate.confidence, isNutritionOverridden: candidate.isUserEdited,
            isUserEdited: candidate.isUserEdited)
    }
}
