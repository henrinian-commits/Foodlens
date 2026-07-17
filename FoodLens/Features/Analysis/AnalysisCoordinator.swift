import Foundation
import Observation

enum AnalysisState: Equatable {
    case preparing, analyzing, ready, partial, unable(String), failed(String), cancelled
}

enum AnalysisSaveDestination: Hashable {
    case newMeal
    case existingMeal(UUID)
}

enum AnalysisMode: Equatable {
    case fast
    case accurate
}

enum AnalysisRecoveryAction: Hashable {
    case retry
    case chooseAnotherPhoto
    case analyzeAccurately
    case manualEntry
}

@MainActor
@Observable
final class AnalysisCoordinator {
    var state: AnalysisState = .preparing
    private(set) var preparedImage: PreparedImage?
    var candidates: [FoodCandidate] = []
    private(set) var warnings: [AnalysisWarning] = []
    private(set) var isSaving = false
    private(set) var didSave = false
    private(set) var mode: AnalysisMode = .fast
    private(set) var lastAnalysisError: GeminiAnalysisError?
    private(set) var permitsAccurateAnalysis = false
    var invalidCandidateIDs: Set<UUID> = []
    var saveErrorMessage: String?

    private let analyzers: FoodImageAnalyzerSet
    private let repository: SwiftDataRepository?
    let nutritionRepository: any NutritionRepository
    let nutritionCalculator = NutritionCalculator()
    let nutritionResolutionLogger: any NutritionResolutionLogging
    private var analysisTask: Task<Void, Never>?
    var nutritionTasks: [UUID: Task<Void, Never>] = [:]
    var nutritionSearchIDs: [UUID: UUID] = [:]
    private var currentAnalysisID: UUID?

    init(
        image: PreparedImage,
        analyzers: FoodImageAnalyzerSet = .mock,
        repository: SwiftDataRepository?,
        nutritionRepository: any NutritionRepository = CompositeNutritionRepository(remote: nil),
        nutritionResolutionLogger: any NutritionResolutionLogging = NutritionResolutionSystemLogger()
    ) {
        preparedImage = image
        self.analyzers = analyzers
        self.repository = repository
        self.nutritionRepository = nutritionRepository
        self.nutritionResolutionLogger = nutritionResolutionLogger
    }

    convenience init(
        image: PreparedImage,
        analyzer: any FoodImageAnalyzer,
        repository: SwiftDataRepository?,
        nutritionRepository: any NutritionRepository = CompositeNutritionRepository(remote: nil),
        nutritionResolutionLogger: any NutritionResolutionLogging = NutritionResolutionSystemLogger()
    ) {
        self.init(
            image: image,
            analyzers: FoodImageAnalyzerSet(fast: analyzer, accurate: analyzer),
            repository: repository,
            nutritionRepository: nutritionRepository,
            nutritionResolutionLogger: nutritionResolutionLogger
        )
    }

    var total: NutritionFacts { candidates.reduce(.zero) { $0.adding($1.nutrition) } }
    var foodReviewCount: Int { candidates.filter(\.needsFoodReview).count }
    var portionReviewCount: Int { candidates.filter(\.needsPortionReview).count }
    var nutritionReviewCount: Int { candidates.filter(\.needsNutritionReview).count }
    var canSave: Bool { !candidates.isEmpty && candidates.allSatisfy { $0.validationMessage == nil } && !isSaving }
    var canAnalyzeAccurately: Bool {
        permitsAccurateAnalysis && mode == .fast && analysisTask == nil && preparedImage != nil
    }
    var allCandidatesHaveLowConfidence: Bool {
        !candidates.isEmpty && candidates.allSatisfy { $0.confidence < 0.5 }
    }
    var recoveryActions: Set<AnalysisRecoveryAction> {
        var actions: Set<AnalysisRecoveryAction> = [.retry, .chooseAnotherPhoto, .manualEntry]
        if canAnalyzeAccurately { actions.insert(.analyzeAccurately) }
        return actions
    }

    func start() {
        run(mode: .fast)
    }

    func retry() {
        state = .preparing
        run(mode: mode)
    }

    func analyzeAccurately() {
        guard canAnalyzeAccurately else { return }
        run(mode: .accurate)
    }

    private func run(mode: AnalysisMode) {
        guard analysisTask == nil, let image = preparedImage else { return }
        cancelNutritionTasks()
        let analyzer = mode == .fast ? analyzers.fast : analyzers.accurate
        let analysisID = UUID()
        currentAnalysisID = analysisID
        self.mode = mode
        permitsAccurateAnalysis = false
        lastAnalysisError = nil
        state = .analyzing
        analysisTask = Task { [weak self] in
            guard let self else { return }
            do {
                let result = try await analyzer.analyze(image)
                guard !Task.isCancelled, currentAnalysisID == analysisID else { return }
                candidates = result.candidates
                warnings = result.warnings
                if result.isAnalyzable {
                    state = result.isPartial ? .partial : .ready
                    startNutritionSearches()
                } else {
                    state = .unable((result.failureReason ?? .unknown).userMessage)
                }
                permitsAccurateAnalysis = mode == .fast
            } catch is CancellationError {
                guard currentAnalysisID == analysisID else { return }
                lastAnalysisError = .cancelled
                state = .cancelled
            } catch let error as GeminiAnalysisError {
                guard currentAnalysisID == analysisID else { return }
                lastAnalysisError = error
                state = error == .cancelled ? .cancelled : .failed(error.userMessage)
                permitsAccurateAnalysis = mode == .fast && error != .cancelled
            } catch {
                guard currentAnalysisID == analysisID else { return }
                state = .failed("사진을 분석하지 못했어요. 다시 시도해 주세요.")
                permitsAccurateAnalysis = mode == .fast
            }
            if currentAnalysisID == analysisID {
                analysisTask = nil
                currentAnalysisID = nil
            }
        }
    }

    func cancel() {
        currentAnalysisID = nil
        analysisTask?.cancel()
        analysisTask = nil
        cancelNutritionTasks()
        preparedImage = nil
        candidates = []
        warnings = []
        permitsAccurateAnalysis = false
        lastAnalysisError = .cancelled
        state = .cancelled
    }
    func deleteCandidate(id: UUID) {
        nutritionTasks[id]?.cancel()
        nutritionTasks[id] = nil
        nutritionSearchIDs[id] = nil
        candidates.removeAll { $0.id == id }
        invalidCandidateIDs.remove(id)
    }
    func addCandidate(_ candidate: FoodCandidate) { candidates.append(candidate) }
    func beginManualEntry() { candidates = []; warnings = []; permitsAccurateAnalysis = false; state = .ready }
    func updateCandidate(_ candidate: FoodCandidate) {
        guard let index = candidates.firstIndex(where: { $0.id == candidate.id }) else { return }
        let previous = candidates[index]
        var updated = candidate
        let nutritionChanged = updated.nutrition != previous.nutrition
        let lookupChanged = updated.name.trimmingCharacters(in: .whitespacesAndNewlines)
            != previous.name.trimmingCharacters(in: .whitespacesAndNewlines)
            || updated.portion.estimatedAmount != previous.portion.estimatedAmount
            || updated.portion.unit != previous.portion.unit

        if !nutritionChanged, lookupChanged || previous.needsNutritionReview {
            updated.nutrition = .zero
            updated.nutritionSource = .manual
            updated.nutritionState = .idle
            updated.nutritionMatches = []
            updated.nutritionMetadata = nil
            updated.nutritionErrorMessage = nil
        } else if !nutritionChanged {
            updated.nutritionSource = previous.nutritionSource
            updated.nutritionState = previous.nutritionState
            updated.nutritionMatches = previous.nutritionMatches
            updated.nutritionMetadata = previous.nutritionMetadata
            updated.nutritionErrorMessage = previous.nutritionErrorMessage
        }

        candidates[index] = updated
        invalidCandidateIDs.remove(candidate.id)
        refreshReadyState()
        if updated.nutritionState == .idle {
            searchNutrition(candidateID: updated.id)
        }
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
            nutritionSnapshot: candidate.nutrition, nutritionSource: candidate.nutritionSource,
            sourceReferenceID: candidate.nutritionMetadata?.referenceID,
            sourceDisplayName: candidate.nutritionMetadata?.storedDisplayName,
            analysisConfidence: candidate.confidence,
            isNutritionOverridden: candidate.nutritionMetadata?.selectionKind != .automatic,
            isUserEdited: candidate.isUserEdited)
    }

}
