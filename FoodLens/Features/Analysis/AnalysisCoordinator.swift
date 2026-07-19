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
    let nutritionV2: AnalysisNutritionV2Adapter
    private var analysisTask: Task<Void, Never>?
    private var currentAnalysisID: UUID?

    init(
        image: PreparedImage,
        analyzers: FoodImageAnalyzerSet = .mock,
        repository: SwiftDataRepository?,
        nutritionPipeline: NutritionPipelineV2 = .production(remoteProvider: nil)
    ) {
        preparedImage = image
        self.analyzers = analyzers
        self.repository = repository
        nutritionV2 = AnalysisNutritionV2Adapter(pipeline: nutritionPipeline)
        nutritionV2.onChange = { [weak self] in self?.applyNutritionV2Projection() }
    }

    convenience init(
        image: PreparedImage,
        analyzer: any FoodImageAnalyzer,
        repository: SwiftDataRepository?,
        nutritionPipeline: NutritionPipelineV2 = .production(remoteProvider: nil)
    ) {
        self.init(
            image: image,
            analyzers: FoodImageAnalyzerSet(fast: analyzer, accurate: analyzer),
            repository: repository,
            nutritionPipeline: nutritionPipeline
        )
    }

    var total: NutritionFacts { nutritionV2.total }
    var foodReviewCount: Int { candidates.filter(\.needsFoodReview).count }
    var portionReviewCount: Int { candidates.filter(\.needsPortionReview).count }
    var nutritionReviewCount: Int { candidates.filter(\.needsNutritionReview).count }
    var canSave: Bool {
        !candidates.isEmpty
            && candidates.allSatisfy { candidate in
                candidate.validationMessage == nil
                    && nutritionV2.resolution(for: candidate.id)?.state == .resolved
            }
            && !isSaving
    }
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
        let nutritionGenerationToCancel = nutritionV2.generationID
        let nutritionCancellation = Task { [nutritionV2] in
            await nutritionV2.cancelAndWait(expectedGenerationID: nutritionGenerationToCancel)
        }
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
                await nutritionCancellation.value
                guard !Task.isCancelled, currentAnalysisID == analysisID else { return }
                candidates = result.candidates
                warnings = result.warnings
                if result.isAnalyzable {
                    state = result.isPartial ? .partial : .ready
                    startNutritionResolution()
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
        let nutritionGenerationToCancel = nutritionV2.generationID
        currentAnalysisID = nil
        analysisTask?.cancel()
        analysisTask = nil
        Task { [nutritionV2] in
            await nutritionV2.cancelAndWait(expectedGenerationID: nutritionGenerationToCancel)
        }
        preparedImage = nil
        candidates = []
        warnings = []
        permitsAccurateAnalysis = false
        lastAnalysisError = .cancelled
        state = .cancelled
    }
    func deleteCandidate(id: UUID) {
        nutritionV2.delete(candidateID: id)
        candidates.removeAll { $0.id == id }
        invalidCandidateIDs.remove(id)
    }
    func addCandidate(_ candidate: FoodCandidate) {
        candidates.append(candidate)
        _ = nutritionV2.applyManual(candidate: candidate, nutrition: candidate.nutrition)
    }
    func applyManualCandidate(_ candidate: FoodCandidate) {
        if let index = candidates.firstIndex(where: { $0.id == candidate.id }) {
            candidates[index] = candidate
        } else {
            candidates.append(candidate)
        }
        _ = nutritionV2.applyManual(candidate: candidate, nutrition: candidate.nutrition)
        invalidCandidateIDs.remove(candidate.id)
    }
    func beginManualEntry() {
        candidates = []
        warnings = []
        permitsAccurateAnalysis = false
        state = .ready
        nutritionV2.startNewGeneration(candidates: [])
    }
    func updateCandidate(_ candidate: FoodCandidate) {
        guard let index = candidates.firstIndex(where: { $0.id == candidate.id }) else { return }
        let previous = candidates[index]
        let nutritionChanged = candidate.nutrition != previous.nutrition
        let identityChanged = candidate.name.trimmingCharacters(in: .whitespacesAndNewlines)
            != previous.name.trimmingCharacters(in: .whitespacesAndNewlines)
            || candidate.preparation != previous.preparation
            || candidate.portion.unit != previous.portion.unit
        let portionChanged = candidate.portion != previous.portion

        candidates[index] = candidate
        invalidCandidateIDs.remove(candidate.id)
        if nutritionChanged {
            _ = nutritionV2.applyManual(candidate: candidate, nutrition: candidate.nutrition)
        } else if identityChanged {
            nutritionV2.resolveCandidate(candidate)
        } else if portionChanged {
            nutritionV2.updatePortion(candidate: candidate)
        } else {
            nutritionV2.candidates[candidate.id] = candidate
            nutritionV2.notify()
        }
    }

    @discardableResult
    func save(destination: AnalysisSaveDestination, mealType: MealType, eatenAt: Date, existingMeals: [MealEntry]) -> Bool {
        guard !isSaving, !didSave else { return false }
        invalidCandidateIDs = Set(candidates.compactMap { candidate in
            candidate.validationMessage == nil
                && nutritionV2.resolution(for: candidate.id)?.state == .resolved ? nil : candidate.id
        })
        guard invalidCandidateIDs.isEmpty, canSave, let repository else { return false }
        isSaving = true
        defer { isSaving = false }
        do {
            let foods = try candidates.map(makeFood)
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

    private func makeFood(_ candidate: FoodCandidate) throws -> FoodEntry {
        guard let resolution = nutritionV2.resolution(for: candidate.id) else {
            throw NutritionV2PersistenceMappingError.unresolved
        }
        return try NutritionV2FoodEntrySnapshot(
            candidate: candidate,
            resolution: resolution
        ).makeFoodEntry()
    }

}
