import XCTest
@testable import FoodLens

final class NutritionValuesTests: XCTestCase {
    func testNutritionFactsRejectInvalidValues() {
        let facts = NutritionFacts(
            energyKcal: -.infinity,
            carbohydrateGrams: -10,
            proteinGrams: .nan,
            fatGrams: .infinity
        )

        XCTAssertEqual(facts, .zero)
    }

    func testNutritionFactsScaleAndAdd() {
        let base = NutritionFacts(
            energyKcal: 100,
            carbohydrateGrams: 12,
            proteinGrams: 5,
            fatGrams: 3
        )

        XCTAssertEqual(base.scaled(by: -1), .zero)
        XCTAssertEqual(
            base.adding(base),
            NutritionFacts(
                energyKcal: 200,
                carbohydrateGrams: 24,
                proteinGrams: 10,
                fatGrams: 6
            )
        )
    }

    func testPortionEstimateNormalizesRangeAndUnits() {
        let portion = PortionEstimate(
            estimatedAmount: 150,
            minimumAmount: 200,
            maximumAmount: -10,
            unit: .milliliter,
            count: .nan,
            servingDescription: "한 컵"
        )

        XCTAssertEqual(portion.estimatedAmount, 150)
        XCTAssertEqual(portion.minimumAmount, 150)
        XCTAssertEqual(portion.maximumAmount, 150)
        XCTAssertEqual(portion.unit, .milliliter)
        XCTAssertEqual(portion.unit.symbol, "ml")
        XCTAssertEqual(portion.count, 1)
    }
}

