import XCTest
@testable import FoodLens

final class GeminiValidationTests: XCTestCase {
    private let validator = GeminiResponseValidator()

    func testMultipleFoodsPassSemanticValidation() throws {
        let response = try decode(foods: [
            GeminiTestFixture.food(index: 0),
            GeminiTestFixture.food(index: 1, name: "김치", searchTerms: ["배추김치"])
        ])

        let result = try validator.validate(response)

        XCTAssertEqual(result.foods.count, 2)
        XCTAssertTrue(result.rejectedFoods.isEmpty)
    }

    func testUnanalyzableResponsePreservesTypedReason() throws {
        let response = try GeminiTestFixture.decodePayload(GeminiTestFixture.payload(
            foods: [], isAnalyzable: false, failureReason: "too_dark"
        ))

        let result = try validator.validate(response)

        XCTAssertFalse(result.isAnalyzable)
        XCTAssertEqual(result.failureReason, .tooDark)
    }

    func testFoodCountMismatchIsNormalized() throws {
        let response = try GeminiTestFixture.decodePayload(GeminiTestFixture.payload(foodCount: 99))

        let result = try validator.validate(response)

        XCTAssertEqual(result.foods.count, 1)
        XCTAssertEqual(result.foods.first?.index, 0)
        XCTAssertTrue(result.normalizationViolations.contains(.foodCountMismatch))
    }

    func testDuplicateIndexesAreReassignedByArrayOrder() throws {
        let response = try decode(foods: [
            GeminiTestFixture.food(index: 0),
            GeminiTestFixture.food(index: 0, name: "김치")
        ])

        let result = try validator.validate(response)

        XCTAssertEqual(result.foods.map(\.index), [0, 1])
        XCTAssertTrue(result.normalizationViolations.contains(.duplicateIndex))
    }

    func testEmptySearchTermsFallBackToName() throws {
        let result = try validator.validate(try decode(foods: [
            GeminiTestFixture.food(name: "흰밥", searchTerms: [])
        ]))

        XCTAssertEqual(result.foods.first?.searchTermsKo, ["흰밥"])
    }

    func testMissingOptionalArraysDecodeAsEmpty() throws {
        var food = GeminiTestFixture.food()
        food.removeValue(forKey: "cookingMethods")
        food.removeValue(forKey: "majorIngredients")
        food.removeValue(forKey: "questions")

        let result = try validator.validate(try decode(foods: [food]))

        XCTAssertEqual(result.foods.first?.cookingMethods, [])
        XCTAssertEqual(result.foods.first?.majorIngredients, [])
        XCTAssertEqual(result.foods.first?.questions, [])
    }

    func testNoncriticalArraysAndStringsAreTrimmed() throws {
        var food = GeminiTestFixture.food(searchTerms: [" 하나 ", "둘", "셋"])
        food["nameKo"] = String(repeating: "가", count: 100)
        food["cookingMethods"] = ["굽기", "삶기"]
        food["majorIngredients"] = ["가", "나", "다", "라"]
        food["questions"] = ["질문1", "질문2"]

        let result = try validator.validate(try decode(foods: [food]))
        let normalized = try XCTUnwrap(result.foods.first)

        XCTAssertEqual(normalized.nameKo.count, 80)
        XCTAssertEqual(normalized.searchTermsKo, ["하나", "둘"])
        XCTAssertEqual(normalized.cookingMethods, ["굽기"])
        XCTAssertEqual(normalized.majorIngredients, ["가", "나", "다"])
        XCTAssertEqual(normalized.questions, ["질문1"])
    }

    func testSlightlyOutOfBoundsPositionIsClamped() throws {
        let food = GeminiTestFixture.food(
            position: ["x": -0.02, "y": 0.95, "width": 0.5, "height": 0.2]
        )

        let position = try XCTUnwrap(try validator.validate(try decode(foods: [food])).foods.first?.position)

        XCTAssertEqual(position.x, 0, accuracy: 0.0001)
        XCTAssertEqual(position.y, 0.95, accuracy: 0.0001)
        XCTAssertEqual(position.width, 0.48, accuracy: 0.0001)
        XCTAssertEqual(position.height, 0.05, accuracy: 0.0001)
    }

    func testCompletelyInvalidPositionIsRemovedWithoutRejectingFood() throws {
        let food = GeminiTestFixture.food(
            position: ["x": 5.0, "y": 5.0, "width": 0.4, "height": 0.4]
        )

        let result = try validator.validate(try decode(foods: [food]))

        XCTAssertEqual(result.foods.count, 1)
        XCTAssertNil(result.foods.first?.position)
        XCTAssertTrue(try XCTUnwrap(result.foods.first).normalizationViolations.contains(.invalidPosition))
    }

    func testMissingOrInvalidConfidenceRequiresConfirmation() throws {
        var food = GeminiTestFixture.food()
        food.removeValue(forKey: "confidence")

        let result = try validator.validate(try decode(foods: [food]))
        let normalized = try XCTUnwrap(result.foods.first)

        XCTAssertEqual(normalized.confidence, 0)
        XCTAssertTrue(normalized.requiresConfirmation)
        XCTAssertTrue(normalized.normalizationViolations.contains(.invalidConfidence))
    }

    func testStrictCandidateViolationsRejectOnlyCandidate() throws {
        let cases: [(GeminiSemanticViolation, [String: Any])] = [
            (.emptyName, GeminiTestFixture.food(name: "  ")),
            (.invalidPortion, GeminiTestFixture.food(estimated: -1, minimum: -2, maximum: 1)),
            (.invalidPortion, GeminiTestFixture.food(estimated: 100, minimum: 120, maximum: 150)),
            (.invalidPortion, GeminiTestFixture.food(estimated: 5_100, minimum: 5_000, maximum: 5_200)),
            (.invalidUnit, GeminiTestFixture.food(unit: "oz"))
        ]

        for (violation, food) in cases {
            let result = try validator.validate(try decode(foods: [food]))
            XCTAssertTrue(result.foods.isEmpty)
            XCTAssertEqual(result.rejectedFoods.first?.violation, violation)
        }
    }

    func testTooManyFoodsKeepsFirstEightAndRejectsRemainder() throws {
        let foods = (0...GeminiAnalysisSchema.maximumFoodCount).map {
            GeminiTestFixture.food(index: $0, name: "음식\($0)")
        }

        let result = try validator.validate(try decode(foods: foods))

        XCTAssertEqual(result.foods.count, 8)
        XCTAssertEqual(result.rejectedFoods.count, 1)
        XCTAssertEqual(result.rejectedFoods.first?.violation, .tooManyFoods)
    }

    func testUnsupportedSchemaVersionStillFailsWholeResponse() throws {
        let response = try GeminiTestFixture.decodePayload(GeminiTestFixture.payload(schemaVersion: "2"))

        XCTAssertThrowsError(try validator.validate(response)) { error in
            XCTAssertEqual(error as? GeminiAnalysisError, .semanticValidation(.unsupportedSchemaVersion))
        }
    }

    func testFastSchemaLimitsFoodCountToEight() {
        XCTAssertEqual(GeminiAnalysisSchema.maximumFoodCount, 8)
    }

    private func decode(foods: [[String: Any]]) throws -> GeminiAnalysisResponseDTO {
        try GeminiTestFixture.decodePayload(GeminiTestFixture.payload(foods: foods))
    }
}
