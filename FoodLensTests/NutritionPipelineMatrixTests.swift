import XCTest
@testable import FoodLens

final class NutritionPipelineMatrixTests: XCTestCase {
    private let normalizer = NutritionNormalizer()
    private let matcher = NutritionMatcher()

    func testCompositeIntentBuildsOrderedLossAwareQueries() {
        let intent = makeIntent(
            "칠리 치즈 감자튀김",
            terms: ["치즈 감자튀김"],
            category: "western fast_food",
            ingredients: ["감자", "치즈"]
        )

        XCTAssertEqual(intent.coreFoodTokens, ["감자튀김"])
        XCTAssertEqual(intent.modifierTokens, ["칠리", "치즈"])
        XCTAssertEqual(intent.cookingMethodTokens, ["튀김"])
        XCTAssertEqual(intent.specificity, .composite)
        XCTAssertEqual(intent.ingredientTokens, ["감자", "치즈"])
        let variants = intent.searchVariants()
        XCTAssertEqual(variants.first?.term, "칠리 치즈 감자튀김")
        XCTAssertTrue(variants.contains(.init(term: "칠리치즈감자튀김", specificity: .exact)))
        XCTAssertTrue(variants.contains(.init(term: "치즈 감자튀김", specificity: .modifierReduced)))
        XCTAssertTrue(variants.contains(.init(term: "감자튀김", specificity: .genericFallback)))
    }

    func testGeminiAlternativeTermsRetainRemainingSpecificity() {
        let intent = makeIntent(
            "라구 파스타",
            terms: ["미트소스 파스타", "토마토소스 고기 파스타", "파스타"]
        )
        let variants = intent.searchVariants()

        XCTAssertTrue(variants.contains(.init(term: "미트소스 파스타", specificity: .modifierReduced)))
        XCTAssertTrue(variants.contains(.init(term: "토마토소스 고기 파스타", specificity: .modifierReduced)))
        XCTAssertTrue(variants.contains(.init(term: "파스타", specificity: .genericFallback)))
    }

    func testStandardFoodsAndAliasesProduceLowRiskMatches() {
        let aliases = ["흰밥", "쌀밥", "백미밥"]
        XCTAssertEqual(Set(aliases.map { normalizer.normalize($0).comparisonKey }).count, 1)

        for name in ["바나나", "우유"] {
            let result = matcher.match(
                query: query(name),
                candidates: [NutritionTestFixture.match(name: name, representativeName: name)]
            )
            XCTAssertEqual(result.disposition, .automatic, name)
            XCTAssertEqual(result.risk, .low, name)
        }
    }

    func testCookingMethodsAreSeparatedAndNeverMixedAutomatically() {
        let pairs = [
            ("삶은 감자", "감자튀김"),
            ("감자튀김", "삶은 감자"),
            ("계란후라이", "삶은 계란"),
            ("계란말이", "계란후라이")
        ]
        for (requested, conflicting) in pairs {
            let requestedIntent = makeIntent(requested)
            let conflictingIntent = makeIntent(conflicting)
            XCTAssertTrue(requestedIntent.cookingMethodTokens.isDisjoint(with: conflictingIntent.cookingMethodTokens))
            let result = matcher.match(
                query: query(requested),
                candidates: [NutritionTestFixture.match(name: conflicting, representativeName: conflicting)]
            )
            XCTAssertNotEqual(result.disposition, .automatic, "\(requested) / \(conflicting)")
        }
    }

    func testBroadFoodsRequireSelectionDespiteExactText() {
        for name in ["피자", "김치", "빵", "파스타"] {
            let result = matcher.match(
                query: query(name),
                candidates: [NutritionTestFixture.match(name: name, representativeName: name)]
            )
            XCTAssertEqual(result.disposition, .selectionRequired, name)
            XCTAssertEqual(result.risk, .high, name)
        }
    }

    func testSpecificCompletedFoodsUseExactCandidateButNotSimilarCandidate() {
        for name in ["비빔막국수", "라구 파스타", "김치찌개", "제육볶음"] {
            let exact = matcher.match(
                query: query(name),
                candidates: [NutritionTestFixture.match(name: name, representativeName: name)]
            )
            XCTAssertEqual(exact.disposition, .automatic, name)
        }

        let similar = NutritionTestFixture.match(name: "파스타", representativeName: "파스타")
        XCTAssertEqual(
            matcher.match(query: query("라구 파스타"), candidates: [similar]).disposition,
            .selectionRequired
        )
    }

    func testCompositeMissingModifiersStayManualWithExplanation() {
        for (requested, base) in [
            ("칠리 치즈 감자튀김", "감자튀김"),
            ("베이컨 치즈버거", "치즈버거"),
            ("불고기 치즈 피자", "불고기 피자")
        ] {
            let candidate = NutritionTestFixture.match(name: base, representativeName: base)
            let result = matcher.match(query: query(requested), candidates: [candidate])
            XCTAssertEqual(result.disposition, .selectionRequired, requested)
            XCTAssertFalse(result.candidates.first?.missingModifiers.isEmpty ?? true, requested)
            XCTAssertTrue(result.candidates.first?.recommendationReason.contains("포함 여부 확인") == true)
        }
    }

    func testProductAndUnitMismatchNeverAutoApply() {
        let productQuery = query("A사 매운 라면", category: "processed product")
        let product = NutritionTestFixture.match(
            name: "B사 매운 라면", representativeName: "라면", dataClass: "상용제품", maker: "B사"
        )
        let productResult = matcher.match(query: productQuery, candidates: [product])
        XCTAssertEqual(productResult.disposition, .selectionRequired)
        XCTAssertTrue(productResult.candidates.first?.scoreComponents.contains { $0.name == "productMismatch" } == true)

        let liquid = NutritionTestFixture.match(name: "우유", representativeName: "우유", unit: .milliliter)
        let unitResult = matcher.match(query: query("우유", unit: .gram), candidates: [liquid])
        XCTAssertNotEqual(unitResult.disposition, .automatic)
        XCTAssertTrue(unitResult.candidates.first?.scoreComponents.contains { $0.name == "unitMismatch" } == true)
    }

    func testMFDSMultiQueryDeduplicatesFoodCodeAndKeepsBestQuery() async throws {
        let first = try NutritionTestFixture.response(items: [
            NutritionTestFixture.item(code: "D-LAGU", name: "라구 파스타")
        ])
        let second = try NutritionTestFixture.response(items: [
            NutritionTestFixture.item(code: "D-LAGU", name: "라구 파스타")
        ])
        let transport = MFDSTransportStub(steps: [.response(first, 200), .response(second, 200)])
        let repository = try MFDSNutritionRepository(
            configuration: MFDSConfiguration(apiKey: "fixture-key-not-secret", maximumRetries: 0),
            transport: transport
        )

        let result = try await repository.search(query("라구 파스타"))
        let requestCount = await transport.requestCount()

        XCTAssertEqual(requestCount, 2)
        XCTAssertEqual(result.candidates.count, 1)
        XCTAssertEqual(result.candidates.first?.querySpecificity, .exact)
        XCTAssertEqual(result.candidates.first?.id, "D-LAGU")
    }

    @MainActor
    func testCancellationAlwaysEndsSearchingWithoutChangingFoodReview() async {
        let repository = DelayedNutritionRepository()
        let candidate = FoodCandidate(
            name: "칠리 치즈 감자튀김",
            searchTerms: ["치즈 감자튀김"],
            category: "western fast_food",
            preparation: "튀김",
            portion: PortionEstimate(
                estimatedAmount: 200, minimumAmount: 160, maximumAmount: 240, unit: .gram
            ),
            nutrition: .zero,
            nutritionState: .idle,
            confidence: 0.9
        )
        let coordinator = AnalysisCoordinator(
            image: preparedImage,
            analyzer: MatrixAnalyzer(candidate: candidate),
            repository: nil,
            nutritionPipeline: .production(
                remoteProvider: MFDSRemoteNutritionProvider(repository: repository)
            )
        )
        coordinator.start()
        await waitUntil { coordinator.candidates.first?.nutritionState == .searching }

        await coordinator.cancelNutritionResolution()

        XCTAssertEqual(coordinator.candidates.first?.nutritionState, .cancelled)
        XCTAssertEqual(coordinator.candidates.first?.foodReviewState, .accepted)
        XCTAssertEqual(coordinator.candidates.first?.portionReviewState, .accepted)
        XCTAssertTrue(coordinator.candidates.first?.needsNutritionReview == true)
    }

    private func makeIntent(
        _ name: String,
        terms: [String] = [],
        category: String = "",
        ingredients: [String] = []
    ) -> NutritionSearchIntent {
        normalizer.intent(for: query(name, terms: terms, category: category, ingredients: ingredients))
    }

    private func query(
        _ name: String,
        terms: [String] = [],
        category: String = "",
        ingredients: [String] = [],
        unit: PortionUnit = .gram
    ) -> NutritionSearchQuery {
        NutritionSearchQuery(
            name: name,
            searchTerms: terms,
            category: category,
            majorIngredients: ingredients,
            portion: PortionEstimate(
                estimatedAmount: 200, minimumAmount: 150, maximumAmount: 250, unit: unit
            )
        )
    }

    @MainActor
    private func waitUntil(_ condition: @escaping () -> Bool) async {
        for _ in 0..<500 {
            if condition() { return }
            await Task.yield()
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

private actor DelayedNutritionRepository: NutritionRepository {
    func search(_ query: NutritionSearchQuery) async throws -> NutritionSearchResult {
        try await Task.sleep(nanoseconds: 10_000_000_000)
        return .notFound
    }
}

private struct MatrixAnalyzer: FoodImageAnalyzer {
    let candidate: FoodCandidate

    func analyze(_ image: PreparedImage) async throws -> FoodAnalysisResult {
        FoodAnalysisResult(candidates: [candidate])
    }
}
