import XCTest
@testable import FoodLens

final class NutritionMatchingTests: XCTestCase {
    private let normalizer = NutritionNormalizer()
    private let matcher = NutritionMatcher()

    func testWhitespaceVariantsMatch() {
        XCTAssertEqual(key("비빔 막국수"), key("비빔막국수"))
        XCTAssertEqual(key("라구 파스타"), key("라구파스타"))
    }

    func testEggSynonymsMatch() {
        XCTAssertEqual(key("계란"), key("달걀"))
    }

    func testRiceAndTomatoPastaSynonymsMatch() {
        let riceAliases = ["흰쌀밥", "흰밥", "쌀밥", "백미밥", "백미", "밥"]
        XCTAssertEqual(Set(riceAliases.map(key)), [key("흰밥")])
        XCTAssertEqual(key("토마토 파스타"), key("토마토소스 파스타"))
    }

    func testWhiteRiceDoesNotMergeWithOtherRiceDishes() {
        for otherRice in ["현미밥", "잡곡밥", "흑미밥", "볶음밥"] {
            XCTAssertNotEqual(key("흰쌀밥"), key(otherRice))
        }
    }

    func testParenthesesPunctuationAndSpacesAreHandled() {
        let variants = normalizer.searchVariants(name: "  피자 (고르곤졸라), 대형  ", searchTerms: [])
        XCTAssertTrue(variants.contains("피자 (고르곤졸라) 대형"))
        XCTAssertTrue(variants.contains("고르곤졸라"))
    }

    func testDifferentFoodsAreNotOverMerged() {
        XCTAssertNotEqual(key("김치찌개"), key("된장찌개"))
        XCTAssertNotEqual(key("비빔막국수"), key("물막국수"))
    }

    func testClearExactMatchIsAutomaticallySelected() {
        let result = matcher.match(
            query: NutritionTestFixture.query(),
            candidates: [NutritionTestFixture.match(), NutritionTestFixture.match(id: "2", name: "물냉면")]
        )
        XCTAssertEqual(result.disposition, .automatic)
        XCTAssertEqual(result.selected?.id, "mfds-1")
        XCTAssertTrue(result.selected?.reasons.contains(.exactName) == true)
    }

    func testSearchTermSynonymCanSelectCandidate() {
        let result = matcher.match(
            query: NutritionTestFixture.query(name: "계란", searchTerms: ["달걀"]),
            candidates: [NutritionTestFixture.match(name: "달걀", representativeName: "달걀")]
        )
        XCTAssertEqual(result.disposition, .automatic)
    }

    func testSimilarTopScoresRequireUserSelection() {
        let candidates = [
            NutritionTestFixture.match(id: "1"),
            NutritionTestFixture.match(id: "2")
        ]
        let result = matcher.match(query: NutritionTestFixture.query(), candidates: candidates)
        XCTAssertEqual(result.disposition, .selectionRequired)
        XCTAssertNil(result.selected)
    }

    func testSingleMFDSNormalizedExactNameIsAutomaticallySelected() {
        let exact = NutritionTestFixture.match(name: "백미밥", representativeName: "백미밥")
        let result = matcher.match(
            query: NutritionTestFixture.query(name: "흰쌀밥"),
            candidates: [exact, NutritionTestFixture.match(id: "2", name: "흰쌀죽")]
        )

        XCTAssertEqual(result.disposition, .automatic)
        XCTAssertEqual(result.selected?.id, exact.id)
        XCTAssertEqual(result.autoSelectReason, .mfdsExactName)
    }

    func testBroadPizzaIsNotAutomaticallySelectedOnExactName() {
        let exact = NutritionTestFixture.match(name: "피자", representativeName: "피자")
        let result = matcher.match(
            query: NutritionTestFixture.query(name: "피자"),
            candidates: [exact]
        )

        XCTAssertEqual(result.disposition, .selectionRequired)
        XCTAssertNil(result.selected)
        XCTAssertEqual(result.autoSelectReason, .broadFood)
    }

    func testLowScoreIsNeverAutomaticallySelected() {
        let result = matcher.match(
            query: NutritionTestFixture.query(name: "파스타"),
            candidates: [NutritionTestFixture.match(name: "토마토 파스타", representativeName: "면요리")]
        )
        XCTAssertEqual(result.disposition, .selectionRequired)
    }

    func testOnlyFiveCandidatesAreExposed() {
        let candidates = (0..<8).map {
            NutritionTestFixture.match(id: "\($0)", name: "비빔막국수", representativeName: "비빔막국수")
        }
        XCTAssertEqual(matcher.match(query: NutritionTestFixture.query(), candidates: candidates).candidates.count, 5)
    }

    func testGeneralFoodRanksAboveUnbrandedCommercialProduct() {
        let general = NutritionTestFixture.match(id: "general")
        let product = NutritionTestFixture.match(
            id: "product", dataClass: "상용제품", maker: "테스트식품"
        )
        let result = matcher.match(query: NutritionTestFixture.query(), candidates: [product, general])
        XCTAssertEqual(result.selected?.id, "general")
    }

    func testHundredGramsScalesToTwoHundredGrams() throws {
        let result = try NutritionCalculator().calculate(
            candidate: NutritionTestFixture.match(kcal: 150),
            portion: NutritionTestFixture.query().portion
        )
        XCTAssertEqual(result.estimated.energyKcal, 300)
        XCTAssertEqual(result.estimated.carbohydrateGrams, 50)
    }

    func testMinimumAndMaximumAmountsScale() throws {
        let result = try NutritionCalculator().calculate(
            candidate: NutritionTestFixture.match(kcal: 100),
            portion: NutritionTestFixture.query().portion
        )
        XCTAssertEqual(result.minimum.energyKcal, 150)
        XCTAssertEqual(result.maximum.energyKcal, 250)
    }

    func testGramAndMilliliterMismatchIsBlocked() {
        XCTAssertThrowsError(try NutritionCalculator().calculate(
            candidate: NutritionTestFixture.match(unit: .milliliter),
            portion: NutritionTestFixture.query(unit: .gram).portion
        )) { XCTAssertEqual($0 as? NutritionScalingError, .unitMismatch) }
    }

    func testZeroBasisIsBlocked() {
        XCTAssertThrowsError(try NutritionCalculator().calculate(
            candidate: NutritionTestFixture.match(amount: 0),
            portion: NutritionTestFixture.query().portion
        )) { XCTAssertEqual($0 as? NutritionScalingError, .invalidBasis) }
    }

    func testRoundingPolicyIsCentralized() throws {
        let match = NutritionTestFixture.match(amount: 3, kcal: 10)
        let result = try NutritionCalculator().calculate(
            candidate: match,
            portion: NutritionTestFixture.query(amount: 1, minimum: 1, maximum: 1).portion
        )
        XCTAssertEqual(result.estimated.energyKcal, 3)
        XCTAssertEqual(result.estimated.carbohydrateGrams, 8.3)
    }

    func testServingCountDoesNotMultiplyAmountTwice() throws {
        let first = try NutritionCalculator().calculate(
            candidate: NutritionTestFixture.match(kcal: 100),
            portion: NutritionTestFixture.query(count: 1).portion
        )
        let second = try NutritionCalculator().calculate(
            candidate: NutritionTestFixture.match(kcal: 100),
            portion: NutritionTestFixture.query(count: 2).portion
        )
        XCTAssertEqual(first, second)
    }

    private func key(_ value: String) -> String {
        normalizer.normalize(value).comparisonKey
    }
}
