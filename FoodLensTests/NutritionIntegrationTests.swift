import XCTest
import SwiftData
@testable import FoodLens

@MainActor
final class NutritionIntegrationTests: XCTestCase {
    func testRemoteAutomaticMatchUpdatesCandidateNutrition() async {
        let match = NutritionTestFixture.match(kcal: 150)
        let repository = NutritionRepositoryStub(result: .init(
            disposition: .automatic, selected: match, candidates: [match]
        ))
        let coordinator = makeCoordinator(repository: repository)

        coordinator.start()
        await waitUntil { coordinator.candidates.first?.nutritionState == .resolved }

        XCTAssertEqual(coordinator.candidates.first?.nutrition.energyKcal, 300)
        XCTAssertEqual(coordinator.candidates.first?.nutritionSource, .mfds)
        XCTAssertEqual(coordinator.candidates.first?.nutritionMetadata?.referenceID, match.id)
        XCTAssertFalse(coordinator.candidates[0].needsNutritionReview)
        XCTAssertEqual(coordinator.total.energyKcal, 300)
    }

    func testAmbiguousCandidatesWaitForUserSelection() async {
        let first = NutritionTestFixture.match(id: "1", kcal: 100)
        let second = NutritionTestFixture.match(id: "2", name: "막국수", kcal: 120)
        let repository = NutritionRepositoryStub(result: .init(
            disposition: .selectionRequired, selected: nil, candidates: [first, second]
        ))
        let coordinator = makeCoordinator(repository: repository)

        coordinator.start()
        await waitUntil { coordinator.candidates.first?.nutritionState == .selectionRequired }
        XCTAssertEqual(coordinator.candidates.first?.nutritionMatches.count, 2)
        XCTAssertEqual(coordinator.candidates.first?.nutrition, .zero)

        XCTAssertTrue(coordinator.selectNutrition(candidateID: candidateID(coordinator), match: second))
        XCTAssertEqual(coordinator.candidates.first?.nutritionState, .selectedMatch)
        XCTAssertEqual(coordinator.candidates.first?.nutrition.energyKcal, 240)
        XCTAssertEqual(coordinator.candidates.first?.nutritionMetadata?.selectionKind, .user)
        XCTAssertFalse(coordinator.candidates[0].needsNutritionReview)
    }

    func testNoCandidateKeepsGeminiNameAndAllowsManualEntry() async {
        let coordinator = makeCoordinator(repository: NutritionRepositoryStub(result: .notFound))
        coordinator.start()
        await waitUntil { coordinator.candidates.first?.nutritionState == .notFound }

        let original = coordinator.candidates[0]
        XCTAssertEqual(original.name, "비빔막국수")
        let editor = CandidateEditorModel(candidate: original)
        editor.energy = "330"
        let manual = editor.candidate()
        XCTAssertEqual(manual?.nutritionState, .manual)
        XCTAssertEqual(manual?.nutrition.energyKcal, 330)
    }

    func testWhiteRiceAutomaticallyUsesSeedAndUpdatesAllReviewStates() async {
        let remote = NutritionRepositoryStub(error: .offline)
        let coordinator = makeCoordinator(
            repository: CompositeNutritionRepository(remote: remote),
            candidate: candidate(name: "흰쌀밥")
        )

        coordinator.start()
        await waitUntil { coordinator.candidates.first?.nutritionState == .resolved }

        let rice = coordinator.candidates[0]
        let remoteCallCount = await remote.callCount()
        XCTAssertEqual(remoteCallCount, 0)
        XCTAssertEqual(rice.nutritionSource, .seed)
        XCTAssertEqual(rice.selectedNutritionCandidateID, "D301-022000000-0001")
        XCTAssertEqual(rice.nutrition.energyKcal, 332)
        XCTAssertEqual(rice.nutrition.carbohydrateGrams, 74.7)
        XCTAssertEqual(rice.nutrition.proteinGrams, 6.7)
        XCTAssertEqual(rice.nutrition.fatGrams, 0.6)
        XCTAssertFalse(rice.needsFoodReview)
        XCTAssertFalse(rice.needsPortionReview)
        XCTAssertFalse(rice.needsNutritionReview)
        XCTAssertEqual(coordinator.total, rice.nutrition)
        XCTAssertTrue(coordinator.canSave)
    }

    func testPizzaSelectionNeedsOnlyNutritionReview() async {
        let pizza = NutritionTestFixture.match(name: "피자", representativeName: "피자")
        let repository = NutritionRepositoryStub(result: NutritionSearchResult(
            disposition: .selectionRequired,
            selected: nil,
            candidates: [pizza],
            source: .mfds,
            autoSelectReason: .broadFood
        ))
        let coordinator = makeCoordinator(repository: repository, candidate: candidate(name: "피자"))

        coordinator.start()
        await waitUntil { coordinator.candidates.first?.nutritionState == .selectionRequired }

        let result = coordinator.candidates[0]
        XCTAssertFalse(result.needsFoodReview)
        XCTAssertFalse(result.needsPortionReview)
        XCTAssertTrue(result.needsNutritionReview)
        XCTAssertEqual(result.validationMessage, "영양정보를 선택해 주세요.")
    }

    func testNoChiliCheeseFriesMatchKeepsRecognitionWithoutFoodWarning() async {
        let coordinator = makeCoordinator(
            repository: NutritionRepositoryStub(result: .notFound),
            candidate: candidate(name: "칠리 치즈 감자튀김")
        )

        coordinator.start()
        await waitUntil { coordinator.candidates.first?.nutritionState == .notFound }

        let result = coordinator.candidates[0]
        XCTAssertEqual(result.name, "칠리 치즈 감자튀김")
        XCTAssertEqual(result.portion.estimatedAmount, 200)
        XCTAssertFalse(result.needsFoodReview)
        XCTAssertFalse(result.needsPortionReview)
        XCTAssertTrue(result.needsNutritionReview)
        XCTAssertEqual(result.validationMessage, "영양정보를 찾지 못했어요.")
        XCTAssertFalse(coordinator.canSave)
    }

    func testEditingFoodNameWithoutNutritionValuesRunsSearchAgain() async throws {
        let match = NutritionTestFixture.match(name: "흰쌀밥", representativeName: "백미밥", kcal: 148)
        let repository = SequencedNutritionRepositoryStub(results: [
            .notFound,
            NutritionSearchResult(
                disposition: .automatic,
                selected: match,
                candidates: [match],
                source: .mfds,
                autoSelectReason: .mfdsExactName
            )
        ])
        let coordinator = makeCoordinator(
            repository: repository,
            candidate: candidate(name: "칠리 치즈 감자튀김")
        )
        coordinator.start()
        await waitUntil { coordinator.candidates.first?.nutritionState == .notFound }

        let editor = CandidateEditorModel(candidate: coordinator.candidates[0])
        editor.name = "흰쌀밥"
        coordinator.updateCandidate(try XCTUnwrap(editor.candidate()))
        await waitUntil { coordinator.candidates.first?.nutritionState == .resolved }

        let callCount = await repository.callCount()
        XCTAssertEqual(callCount, 1)
        XCTAssertEqual(coordinator.candidates.first?.nutritionSource, .seed)
        XCTAssertEqual(coordinator.candidates.first?.nutrition.energyKcal, 332)
        XCTAssertEqual(coordinator.total.energyKcal, 332)
        XCTAssertFalse(coordinator.candidates[0].needsNutritionReview)
    }

    func testNetworkFailureKeepsGeminiCandidate() async {
        let coordinator = makeCoordinator(repository: NutritionRepositoryStub(error: .offline))
        coordinator.start()
        await waitUntil { coordinator.candidates.first?.nutritionState == .unavailable }

        XCTAssertEqual(coordinator.candidates.first?.name, "비빔막국수")
        XCTAssertEqual(coordinator.candidates.first?.portion.estimatedAmount, 200)
        XCTAssertEqual(coordinator.candidates.first?.nutrition, .zero)
    }

    func testNetworkFailureDoesNotTrustLegacyEmbeddedNutrition() async {
        var seedCandidate = candidate(name: "배추김치")
        seedCandidate.nutrition = NutritionFacts(
            energyKcal: 18,
            carbohydrateGrams: 3,
            proteinGrams: 1,
            fatGrams: 0.3
        )
        seedCandidate.nutritionSource = .seed
        seedCandidate.nutritionState = .resolved
        let repository = NutritionRepositoryStub(error: .offline)
        let coordinator = makeCoordinator(
            repository: repository,
            candidate: seedCandidate
        )

        coordinator.start()
        for _ in 0..<500 {
            if await repository.callCount() > 0 { break }
            await Task.yield()
        }
        await waitUntil { coordinator.candidates.first?.nutritionState == .networkError }

        XCTAssertEqual(coordinator.candidates.first?.name, "배추김치")
        XCTAssertEqual(coordinator.candidates.first?.nutrition, .zero)
        XCTAssertTrue(coordinator.candidates[0].needsNutritionReview)
    }

    func testUnitMismatchNeverAppliesNutrition() async {
        let mismatch = NutritionTestFixture.match(unit: .milliliter)
        let repository = NutritionRepositoryStub(result: .init(
            disposition: .automatic, selected: mismatch, candidates: [mismatch]
        ))
        let coordinator = makeCoordinator(repository: repository)
        coordinator.start()
        await waitUntil { coordinator.candidates.first?.nutritionState == .unitMismatch }

        XCTAssertEqual(coordinator.candidates.first?.nutrition, .zero)
        XCTAssertFalse(coordinator.canSave)
    }

    func testSelectionUpdatesMealTotalImmediately() async {
        let match = NutritionTestFixture.match(kcal: 100)
        let repository = NutritionRepositoryStub(result: .init(
            disposition: .selectionRequired, selected: nil, candidates: [match]
        ))
        let coordinator = makeCoordinator(repository: repository)
        coordinator.start()
        await waitUntil { coordinator.candidates.first?.nutritionState == .selectionRequired }

        XCTAssertEqual(coordinator.total.energyKcal, 0)
        XCTAssertTrue(coordinator.selectNutrition(candidateID: candidateID(coordinator), match: match))
        XCTAssertEqual(coordinator.total.energyKcal, 200)
    }

    func testSavedFoodKeepsMFDSReferenceAndSnapshot() async throws {
        let container = try ModelContainerFactory.makeInMemory()
        let swiftData = SwiftDataRepository(modelContext: container.mainContext)
        let match = NutritionTestFixture.match(id: "MFDS-FOOD-1", kcal: 150)
        let repository = NutritionRepositoryStub(result: .init(
            disposition: .automatic, selected: match, candidates: [match]
        ))
        let coordinator = makeCoordinator(repository: repository, swiftData: swiftData)
        coordinator.start()
        await waitUntil { coordinator.candidates.first?.nutritionState == .resolved }

        XCTAssertTrue(coordinator.save(
            destination: .newMeal, mealType: .lunch, eatenAt: .now, existingMeals: []
        ))
        let food = try XCTUnwrap(container.mainContext.fetch(FetchDescriptor<FoodEntry>()).first)
        XCTAssertEqual(food.nutritionSource, .mfds)
        XCTAssertEqual(food.sourceReferenceID, "MFDS-FOOD-1")
        XCTAssertTrue(food.sourceDisplayName?.contains("100g 기준") == true)
        XCTAssertEqual(food.nutritionSnapshot.energyKcal, 300)
    }

    func testExistingStoredSnapshotIsNeverRecalculated() async throws {
        let stored = FoodEntry(
            name: "기존 음식",
            portion: PortionEstimate(estimatedAmount: 200, minimumAmount: 200, maximumAmount: 200, unit: .gram),
            nutritionSnapshot: NutritionFacts(energyKcal: 500, carbohydrateGrams: 50, proteinGrams: 20, fatGrams: 10),
            nutritionSource: .manual
        )
        let before = stored.nutritionSnapshot
        let coordinator = makeCoordinator(repository: NutritionRepositoryStub(result: .notFound))
        coordinator.start()
        await waitUntil { coordinator.candidates.first?.nutritionState == .notFound }
        XCTAssertEqual(stored.nutritionSnapshot, before)
    }

    func testCancellingSelectionRestoresCandidateState() async {
        let match = NutritionTestFixture.match(kcal: 100)
        let repository = NutritionRepositoryStub(result: .init(
            disposition: .selectionRequired, selected: nil, candidates: [match]
        ))
        let coordinator = makeCoordinator(repository: repository)
        coordinator.start()
        await waitUntil { coordinator.candidates.first?.nutritionState == .selectionRequired }
        let original = coordinator.candidates[0]

        coordinator.beginNutritionEditing(candidateID: original.id)
        coordinator.searchNutrition(candidateID: original.id, searchTerm: "다른 검색어")
        coordinator.restoreCandidate(original)
        XCTAssertEqual(coordinator.candidates[0], original)
    }

    private func makeCoordinator(
        repository: any NutritionRepository,
        swiftData: SwiftDataRepository? = nil,
        candidate: FoodCandidate? = nil
    ) -> AnalysisCoordinator {
        let analysisCandidate = candidate ?? self.candidate(name: "비빔막국수")
        return AnalysisCoordinator(
            image: preparedImage,
            analyzer: NutritionAnalyzerStub(candidate: analysisCandidate),
            repository: swiftData,
            nutritionPipeline: .production(
                remoteProvider: MFDSRemoteNutritionProvider(repository: repository)
            )
        )
    }

    private func candidate(name: String) -> FoodCandidate {
        FoodCandidate(
            name: name,
            searchName: name,
            searchTerms: [name],
            category: "면류",
            preparation: "비빔",
            portion: PortionEstimate(
                estimatedAmount: 200, minimumAmount: 150, maximumAmount: 250, unit: .gram
            ),
            nutrition: .zero,
            nutritionState: .unresolved,
            confidence: 0.9
        )
    }

    private func candidateID(_ coordinator: AnalysisCoordinator) -> UUID {
        coordinator.candidates[0].id
    }

    private func waitUntil(_ condition: @escaping () -> Bool) async {
        for _ in 0..<500 {
            if condition() { return }
            try? await Task.sleep(nanoseconds: 1_000_000)
        }
    }

    private var preparedImage: PreparedImage {
        PreparedImage(
            jpegData: Data([0xFF, 0xD8, 0xFF, 0xD9]),
            pixelWidth: 10, pixelHeight: 10, byteCount: 4,
            mimeType: "image/jpeg", preprocessingVersion: "test",
            originalPixelWidth: 10, originalPixelHeight: 10
        )
    }
}

private struct NutritionAnalyzerStub: FoodImageAnalyzer {
    let candidate: FoodCandidate
    func analyze(_ image: PreparedImage) async throws -> FoodAnalysisResult {
        FoodAnalysisResult(candidates: [candidate])
    }
}
