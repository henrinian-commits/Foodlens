import SwiftData
import XCTest
@testable import FoodLens

@MainActor
final class FoodAnalysisTests: XCTestCase {
    func testPreparedImageIsPassedToAnalyzerAndMultipleCandidatesReturn() async throws {
        let image = preparedImage()
        let recorder = ImageRecorder()
        let result = try await MockFoodImageAnalyzer(delayNanoseconds: 0) { received in recorder.image = received }.analyze(image)
        XCTAssertEqual(recorder.image, image)
        XCTAssertEqual(result.candidates.count, 3)
    }

    func testSingleFoodScenario() async throws {
        let result = try await MockFoodImageAnalyzer(scenario: .singleFood, delayNanoseconds: 0).analyze(preparedImage())
        XCTAssertEqual(result.candidates.map(\.name), ["흰밥"])
    }

    func testPartialSuccessMarksOnlyProblemCandidate() async throws {
        let result = try await MockFoodImageAnalyzer(scenario: .partialSuccess, delayNanoseconds: 0).analyze(preparedImage())
        XCTAssertTrue(result.isPartial)
        XCTAssertEqual(result.candidates.filter(\.requiresConfirmation).count, 1)
        XCTAssertEqual(result.candidates.filter(\.requiresConfirmation).first?.name, "김치")
    }

    func testAnalyzerErrorBecomesUserFacingFailure() async {
        let coordinator = AnalysisCoordinator(image: preparedImage(), analyzer: MockFoodImageAnalyzer(scenario: .error, delayNanoseconds: 0), repository: nil)
        coordinator.start()
        await waitUntil { if case .failed = coordinator.state { return true }; return false }
        if case .failed(let message) = coordinator.state { XCTAssertFalse(message.contains("mock")) } else { XCTFail() }
    }

    func testAnalysisCancellationClearsTemporaryState() async {
        let coordinator = AnalysisCoordinator(image: preparedImage(), analyzer: MockFoodImageAnalyzer(scenario: .slow), repository: nil)
        coordinator.start(); coordinator.cancel(); await Task.yield()
        XCTAssertEqual(coordinator.state, .cancelled)
        XCTAssertNil(coordinator.preparedImage)
        XCTAssertTrue(coordinator.candidates.isEmpty)
    }

    func testFastUnableDoesNotAutomaticallyCallAccurateAnalyzer() async {
        let fast = RecordingFoodImageAnalyzer(result: .init(
            isAnalyzable: false,
            failureReason: .unknown,
            candidates: []
        ))
        let accurate = RecordingFoodImageAnalyzer(result: .init(candidates: []))
        let coordinator = AnalysisCoordinator(
            image: preparedImage(),
            analyzers: .init(fast: fast, accurate: accurate),
            repository: nil
        )

        coordinator.start()
        await waitUntil { if case .unable = coordinator.state { return true }; return false }

        let fastCalls = await fast.callCount()
        let accurateCalls = await accurate.callCount()
        XCTAssertEqual(fastCalls, 1)
        XCTAssertEqual(accurateCalls, 0)
        XCTAssertTrue(coordinator.canAnalyzeAccurately)
    }

    func testSemanticValidationFailureDoesNotAutomaticallyCallAccurateAnalyzer() async {
        let fast = RecordingFoodImageAnalyzer(error: .semanticValidation(.emptyName))
        let accurate = RecordingFoodImageAnalyzer(result: .init(candidates: []))
        let coordinator = AnalysisCoordinator(
            image: preparedImage(),
            analyzers: .init(fast: fast, accurate: accurate),
            repository: nil
        )

        coordinator.start()
        await waitUntil { if case .failed = coordinator.state { return true }; return false }

        let accurateCalls = await accurate.callCount()
        XCTAssertEqual(accurateCalls, 0)
        XCTAssertEqual(coordinator.lastAnalysisError, .semanticValidation(.emptyName))
    }

    func testLowConfidenceFastResultDoesNotAutomaticallyCallAccurateAnalyzer() async {
        let lowCandidate = FoodCandidate(
            name: "음식", portion: .init(estimatedAmount: 100, minimumAmount: 80, maximumAmount: 120, unit: .gram),
            nutrition: .zero, confidence: 0.2
        )
        let fast = RecordingFoodImageAnalyzer(result: .init(candidates: [lowCandidate]))
        let accurate = RecordingFoodImageAnalyzer(result: .init(candidates: []))
        let coordinator = AnalysisCoordinator(
            image: preparedImage(), analyzers: .init(fast: fast, accurate: accurate), repository: nil
        )

        coordinator.start()
        await waitUntil { coordinator.state == .ready }

        XCTAssertTrue(coordinator.allCandidatesHaveLowConfidence)
        let accurateCalls = await accurate.callCount()
        XCTAssertEqual(accurateCalls, 0)
    }

    func testAccurateAnalysisRunsOnlyAfterUserSelectionAndRejectsDuplicateStart() async {
        let fast = RecordingFoodImageAnalyzer(result: .init(candidates: MockFoodImageAnalyzer.standardCandidates))
        let accurate = RecordingFoodImageAnalyzer(
            result: .init(candidates: [MockFoodImageAnalyzer.standardCandidates[0]]),
            delayNanoseconds: 20_000_000
        )
        let coordinator = AnalysisCoordinator(
            image: preparedImage(), analyzers: .init(fast: fast, accurate: accurate), repository: nil
        )
        coordinator.start()
        await waitUntil { coordinator.state == .ready }
        let initialAccurateCalls = await accurate.callCount()
        XCTAssertEqual(initialAccurateCalls, 0)

        coordinator.analyzeAccurately()
        coordinator.analyzeAccurately()
        await waitUntil { coordinator.mode == .accurate && coordinator.state == .ready }

        let fastCalls = await fast.callCount()
        let accurateCalls = await accurate.callCount()
        XCTAssertEqual(fastCalls, 1)
        XCTAssertEqual(accurateCalls, 1)
    }

    func testFastTimeoutOffersAllRecoveryActionsWithoutRetry() async {
        let fast = RecordingFoodImageAnalyzer(error: .timeout)
        let accurate = RecordingFoodImageAnalyzer(result: .init(candidates: []))
        let coordinator = AnalysisCoordinator(
            image: preparedImage(), analyzers: .init(fast: fast, accurate: accurate), repository: nil
        )

        coordinator.start()
        await waitUntil { if case .failed = coordinator.state { return true }; return false }

        let fastCalls = await fast.callCount()
        let accurateCalls = await accurate.callCount()
        XCTAssertEqual(fastCalls, 1)
        XCTAssertEqual(accurateCalls, 0)
        XCTAssertEqual(coordinator.lastAnalysisError, .timeout)
        XCTAssertEqual(
            coordinator.recoveryActions,
            [.retry, .chooseAnotherPhoto, .analyzeAccurately, .manualEntry]
        )
    }

    func testModelNotAnalyzableReasonsUseSafeUserMessages() async {
        let cases: [(FoodAnalysisFailureReason, String)] = [
            (.notFood, "사진에서 음식을 찾지 못했어요."),
            (.tooBlurry, "사진이 흐려요."),
            (.tooDark, "사진이 너무 어두워요."),
            (.occluded, "음식이 가려져 있어요."),
            (.unknown, "사진에서 음식을 확인하기 어려워요.")
        ]

        for (reason, expectedText) in cases {
            let analyzer = RecordingFoodImageAnalyzer(result: .init(
                isAnalyzable: false,
                failureReason: reason,
                candidates: []
            ))
            let coordinator = AnalysisCoordinator(
                image: preparedImage(),
                analyzers: .init(fast: analyzer, accurate: analyzer),
                repository: nil
            )
            coordinator.start()
            await waitUntil { if case .unable = coordinator.state { return true }; return false }

            guard case .unable(let message) = coordinator.state else {
                return XCTFail("Expected unable state")
            }
            XCTAssertTrue(message.contains(expectedText))
            XCTAssertEqual(
                coordinator.recoveryActions,
                [.retry, .chooseAnotherPhoto, .analyzeAccurately, .manualEntry]
            )
        }
    }

    func testTechnicalFailuresUseSeparatedSafeMessages() {
        XCTAssertEqual(GeminiAnalysisError.transport.userMessage, "분석 서버에 연결하지 못했어요.")
        XCTAssertEqual(GeminiAnalysisError.server(statusCode: 503).userMessage, "분석 서버에 연결하지 못했어요.")
        XCTAssertEqual(GeminiAnalysisError.decoding.userMessage, "분석 결과를 처리하지 못했어요.")
        XCTAssertEqual(
            GeminiAnalysisError.semanticValidation(.invalidPortion).userMessage,
            "일부 분석 결과를 확인해야 해요."
        )
    }

    func testCandidateEditAndCancellationSemantics() {
        let original = candidate("밥", kcal: 300)
        let editor = CandidateEditorModel(candidate: original)
        editor.name = "현미밥"; editor.amount = "250"; editor.maximum = "300"; editor.energy = "320"
        let edited = editor.candidate()
        XCTAssertEqual(edited?.name, "현미밥")
        XCTAssertEqual(edited?.portion.estimatedAmount, 250)
        XCTAssertEqual(edited?.nutrition.energyKcal, 320)
        XCTAssertEqual(original.name, "밥")
    }

    func testCandidateValidationRejectsInvalidNumbersAndRange() {
        let editor = CandidateEditorModel(candidate: candidate("밥", kcal: 300))
        editor.amount = "nan"
        XCTAssertNil(editor.candidate())
        editor.amount = "100"; editor.minimum = "120"; editor.maximum = "130"
        XCTAssertNil(editor.candidate())
    }

    func testCandidateAddDeleteAndTotalsRecalculateImmediately() async {
        let coordinator = await readyCoordinator()
        let initial = coordinator.total.energyKcal
        let added = candidate("추가", kcal: 50)
        coordinator.addCandidate(added)
        XCTAssertEqual(coordinator.total.energyKcal, initial + 50)
        coordinator.deleteCandidate(id: added.id)
        XCTAssertEqual(coordinator.total.energyKcal, initial)
    }

    func testDeletingAllCandidatesDisablesSave() async {
        let coordinator = await readyCoordinator()
        coordinator.candidates.forEach { coordinator.deleteCandidate(id: $0.id) }
        XCTAssertFalse(coordinator.canSave)
    }

    func testNewMealSaveCreatesOneMealAndMultipleFoodsWithoutPhoto() async throws {
        let container = try ModelContainerFactory.makeInMemory()
        let repository = SwiftDataRepository(modelContext: container.mainContext)
        let coordinator = await readyCoordinator(repository: repository)
        XCTAssertTrue(coordinator.save(destination: .newMeal, mealType: .lunch, eatenAt: .now, existingMeals: []))
        let meals = try container.mainContext.fetch(FetchDescriptor<MealEntry>())
        XCTAssertEqual(meals.count, 1)
        XCTAssertEqual(meals[0].foods.count, 3)
        XCTAssertNil(meals[0].photoRelativePath)
        XCTAssertNil(coordinator.preparedImage)
    }

    func testExistingMealSaveKeepsMealCountAndAddsFoods() async throws {
        let container = try ModelContainerFactory.makeInMemory()
        let repository = SwiftDataRepository(modelContext: container.mainContext)
        let meal = MealEntry(mealType: .dinner)
        try repository.insertMeal(meal)
        let coordinator = await readyCoordinator(repository: repository)
        XCTAssertTrue(coordinator.save(destination: .existingMeal(meal.id), mealType: .snack, eatenAt: .now, existingMeals: [meal]))
        XCTAssertEqual(try container.mainContext.fetch(FetchDescriptor<MealEntry>()).count, 1)
        XCTAssertEqual(meal.foods.count, 3)
    }

    func testDuplicateSaveIsBlocked() async throws {
        let container = try ModelContainerFactory.makeInMemory()
        let coordinator = await readyCoordinator(repository: SwiftDataRepository(modelContext: container.mainContext))
        XCTAssertTrue(coordinator.save(destination: .newMeal, mealType: .lunch, eatenAt: .now, existingMeals: []))
        XCTAssertFalse(coordinator.save(destination: .newMeal, mealType: .lunch, eatenAt: .now, existingMeals: []))
    }

    func testInvalidCandidateBlocksSave() async throws {
        let container = try ModelContainerFactory.makeInMemory()
        let coordinator = await readyCoordinator(repository: SwiftDataRepository(modelContext: container.mainContext))
        var invalid = candidate("확인 필요", kcal: 10); invalid.requiresConfirmation = true
        coordinator.addCandidate(invalid)
        XCTAssertFalse(coordinator.save(destination: .newMeal, mealType: .snack, eatenAt: .now, existingMeals: []))
        XCTAssertTrue(coordinator.invalidCandidateIDs.contains(invalid.id))
    }

    func testCancelDoesNotChangeSwiftData() async throws {
        let container = try ModelContainerFactory.makeInMemory()
        let coordinator = AnalysisCoordinator(image: preparedImage(), analyzer: MockFoodImageAnalyzer(scenario: .slow), repository: SwiftDataRepository(modelContext: container.mainContext))
        coordinator.start(); coordinator.cancel()
        XCTAssertTrue(try container.mainContext.fetch(FetchDescriptor<MealEntry>()).isEmpty)
        XCTAssertTrue(try container.mainContext.fetch(FetchDescriptor<FoodEntry>()).isEmpty)
    }

    private func readyCoordinator(repository: SwiftDataRepository? = nil) async -> AnalysisCoordinator {
        let coordinator = AnalysisCoordinator(image: preparedImage(), analyzer: MockFoodImageAnalyzer(delayNanoseconds: 0), repository: repository)
        coordinator.start()
        await waitUntil { coordinator.state == .ready }
        await coordinator.waitForNutritionResolution()
        for candidate in coordinator.candidates where !candidate.nutritionState.isResolved {
            var manual = candidate
            manual.nutrition = NutritionFacts(
                energyKcal: 100,
                carbohydrateGrams: 10,
                proteinGrams: 5,
                fatGrams: 2
            )
            coordinator.applyManualCandidate(manual)
        }
        return coordinator
    }

    private func waitUntil(_ condition: @escaping () -> Bool) async {
        for _ in 0..<200 { if condition() { return }; try? await Task.sleep(nanoseconds: 1_000_000) }
    }

    private func candidate(_ name: String, kcal: Double) -> FoodCandidate {
        FoodCandidate(name: name, portion: .init(estimatedAmount: 100, minimumAmount: 80, maximumAmount: 120, unit: .gram),
            nutrition: .init(energyKcal: kcal, carbohydrateGrams: 10, proteinGrams: 5, fatGrams: 2))
    }

    private func preparedImage() -> PreparedImage {
        PreparedImage(jpegData: Data([0xFF, 0xD8, 0xFF, 0xD9]), pixelWidth: 10, pixelHeight: 10,
            byteCount: 4, mimeType: "image/jpeg", preprocessingVersion: "test", originalPixelWidth: 10, originalPixelHeight: 10)
    }
}

private final class ImageRecorder: @unchecked Sendable { var image: PreparedImage? }

private actor RecordingFoodImageAnalyzer: FoodImageAnalyzer {
    private let result: FoodAnalysisResult?
    private let error: GeminiAnalysisError?
    private let delayNanoseconds: UInt64
    private var calls = 0

    init(
        result: FoodAnalysisResult? = nil,
        error: GeminiAnalysisError? = nil,
        delayNanoseconds: UInt64 = 0
    ) {
        self.result = result
        self.error = error
        self.delayNanoseconds = delayNanoseconds
    }

    func analyze(_ image: PreparedImage) async throws -> FoodAnalysisResult {
        calls += 1
        if delayNanoseconds > 0 {
            try await Task.sleep(nanoseconds: delayNanoseconds)
        }
        if let error { throw error }
        return result ?? FoodAnalysisResult(candidates: [])
    }

    func callCount() -> Int { calls }
}
