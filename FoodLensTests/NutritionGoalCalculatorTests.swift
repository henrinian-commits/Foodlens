import XCTest
@testable import FoodLens

final class NutritionGoalCalculatorTests: XCTestCase {
    private let referenceDate = Date(timeIntervalSince1970: 1_783_699_200) // 2026-07-11 UTC
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }

    func testMifflinStJeorCalculation() throws {
        let result = try NutritionGoalCalculator.calculate(
            input: validInput(basis: .male, birthYear: 1996, weight: 70, height: 175),
            referenceDate: referenceDate,
            calendar: calendar
        )

        XCTAssertEqual(result.formula, .mifflinStJeor)
        XCTAssertEqual(result.basalMetabolicRateKcal, 1_648.75, accuracy: 0.001)
    }

    func testKatchMcArdleWhenBodyFatIsValid() throws {
        var input = validInput(basis: .female, birthYear: 1990, weight: 80, height: 170)
        input.bodyFatPercentage = 20
        let result = try NutritionGoalCalculator.calculate(
            input: input,
            referenceDate: referenceDate,
            calendar: calendar
        )

        XCTAssertEqual(result.formula, .katchMcArdle)
        XCTAssertEqual(result.basalMetabolicRateKcal, 1_752.4, accuracy: 0.001)
    }

    func testActivityMultipliers() {
        XCTAssertEqual(NutritionGoalCalculator.activityMultiplier(for: .sedentary), 1.2)
        XCTAssertEqual(NutritionGoalCalculator.activityMultiplier(for: .lightlyActive), 1.375)
        XCTAssertEqual(NutritionGoalCalculator.activityMultiplier(for: .moderatelyActive), 1.55)
        XCTAssertEqual(NutritionGoalCalculator.activityMultiplier(for: .veryActive), 1.725)
        XCTAssertEqual(NutritionGoalCalculator.activityMultiplier(for: .extremelyActive), 1.9)
    }

    func testLossMaintenanceAndGainAdjustments() throws {
        var input = validInput()
        input.managementGoal = .weightLoss
        input.goalIntensity = .moderate
        let loss = try calculate(input)

        input.managementGoal = .maintenance
        let maintenance = try calculate(input)

        input.managementGoal = .muscleGain
        let gain = try calculate(input)

        XCTAssertEqual(loss.goalAdjustmentRatio, -0.15)
        XCTAssertEqual(maintenance.goalAdjustmentRatio, 0)
        XCTAssertEqual(gain.goalAdjustmentRatio, 0.15)
        XCTAssertLessThan(loss.target.energyKcal, maintenance.target.energyKcal)
        XCTAssertGreaterThan(gain.target.energyKcal, maintenance.target.energyKcal)
    }

    func testWeightLossTargetNeverFallsBelowBMR() throws {
        var input = validInput()
        input.activityLevel = .sedentary
        input.managementGoal = .weightLoss
        input.goalIntensity = .active
        let result = try calculate(input)

        XCTAssertEqual(result.target.energyKcal, result.basalMetabolicRateKcal, accuracy: 0.001)
    }

    func testInvalidRequiredAndOptionalValues() {
        var input = validInput()
        input.birthYear = 1800
        input.heightCentimeters = 99
        input.weightKilograms = .nan
        input.bodyFatPercentage = 90
        let fields = Set(NutritionGoalCalculator.validate(
            input: input,
            referenceDate: referenceDate,
            calendar: calendar
        ).map(\.field))

        XCTAssertTrue(fields.isSuperset(of: [.birthYear, .height, .weight, .bodyFatPercentage]))
    }

    func testMissingRequiredValuesDoNotProduceGoal() {
        XCTAssertThrowsError(
            try NutritionGoalCalculator.calculate(
                input: NutritionGoalInput(),
                referenceDate: referenceDate,
                calendar: calendar
            )
        )
    }

    func testProvidedFoodEnergyWinsAndFallbackUsesFourFourNine() {
        XCTAssertEqual(
            NutritionGoalCalculator.resolvedFoodEnergyKcal(
                providedEnergyKcal: 123,
                carbohydrateGrams: 10,
                proteinGrams: 5,
                fatGrams: 2
            ),
            123
        )
        XCTAssertEqual(
            NutritionGoalCalculator.resolvedFoodEnergyKcal(
                providedEnergyKcal: nil,
                carbohydrateGrams: 10,
                proteinGrams: 5,
                fatGrams: 2
            ),
            78
        )
    }

    private func validInput(
        basis: CalculationBasis = .female,
        birthYear: Int = 1996,
        weight: Double = 60,
        height: Double = 165
    ) -> NutritionGoalInput {
        NutritionGoalInput(
            calculationBasis: basis,
            birthYear: birthYear,
            heightCentimeters: height,
            weightKilograms: weight,
            activityLevel: .moderatelyActive,
            managementGoal: .maintenance,
            goalIntensity: .moderate
        )
    }

    private func calculate(_ input: NutritionGoalInput) throws -> NutritionGoalCalculation {
        try NutritionGoalCalculator.calculate(
            input: input,
            referenceDate: referenceDate,
            calendar: calendar
        )
    }
}
