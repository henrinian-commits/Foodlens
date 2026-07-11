import Foundation

struct NutritionGoalInput: Equatable, Sendable {
    var calculationBasis: CalculationBasis?
    var birthYear: Int?
    var heightCentimeters: Double?
    var weightKilograms: Double?
    var activityLevel: ActivityLevel?
    var managementGoal: ManagementGoal?
    var goalIntensity: GoalIntensity?
    var bodyFatPercentage: Double?
    var skeletalMuscleMassKilograms: Double?
    var targetWeightKilograms: Double?
    var weeklyExerciseCount: Int?
    var weeklyExerciseMinutes: Int?
    var allergies: [String]
    var dietaryPreference: DietaryPreference
    var avoidedFoods: [String]

    init(
        calculationBasis: CalculationBasis? = nil,
        birthYear: Int? = nil,
        heightCentimeters: Double? = nil,
        weightKilograms: Double? = nil,
        activityLevel: ActivityLevel? = nil,
        managementGoal: ManagementGoal? = nil,
        goalIntensity: GoalIntensity? = nil,
        bodyFatPercentage: Double? = nil,
        skeletalMuscleMassKilograms: Double? = nil,
        targetWeightKilograms: Double? = nil,
        weeklyExerciseCount: Int? = nil,
        weeklyExerciseMinutes: Int? = nil,
        allergies: [String] = [],
        dietaryPreference: DietaryPreference = .none,
        avoidedFoods: [String] = []
    ) {
        self.calculationBasis = calculationBasis
        self.birthYear = birthYear
        self.heightCentimeters = heightCentimeters
        self.weightKilograms = weightKilograms
        self.activityLevel = activityLevel
        self.managementGoal = managementGoal
        self.goalIntensity = goalIntensity
        self.bodyFatPercentage = bodyFatPercentage
        self.skeletalMuscleMassKilograms = skeletalMuscleMassKilograms
        self.targetWeightKilograms = targetWeightKilograms
        self.weeklyExerciseCount = weeklyExerciseCount
        self.weeklyExerciseMinutes = weeklyExerciseMinutes
        self.allergies = allergies
        self.dietaryPreference = dietaryPreference
        self.avoidedFoods = avoidedFoods
    }
}

enum ProfileField: String, Hashable, Sendable {
    case calculationBasis
    case birthYear
    case height
    case weight
    case activityLevel
    case managementGoal
    case goalIntensity
    case bodyFatPercentage
    case skeletalMuscleMass
    case targetWeight
    case weeklyExerciseCount
    case weeklyExerciseMinutes
}

struct ProfileValidationIssue: Equatable, Sendable {
    let field: ProfileField
    let message: String
}

struct NutritionGoalCalculation: Equatable, Sendable {
    let formula: NutritionFormula
    let ageYears: Int
    let basalMetabolicRateKcal: Double
    let activityMultiplier: Double
    let totalDailyEnergyExpenditureKcal: Double
    let goalAdjustmentRatio: Double
    let target: NutritionFacts
}

enum NutritionCalculationError: Error, Equatable {
    case invalidInput([ProfileValidationIssue])
}

enum NutritionGoalCalculator {
    // Mifflin-St Jeor estimates adult BMR from weight, height, age, and calculation basis.
    // Katch-McArdle uses estimated lean mass when valid body-fat data exists. Both are
    // population estimates, not measurements or medical advice. Birth year makes age approximate.
    static func calculate(
        input: NutritionGoalInput,
        referenceDate: Date = .now,
        calendar: Calendar = .autoupdatingCurrent
    ) throws -> NutritionGoalCalculation {
        let issues = validate(input: input, referenceDate: referenceDate, calendar: calendar)
        guard issues.isEmpty else { throw NutritionCalculationError.invalidInput(issues) }

        let currentYear = calendar.component(.year, from: referenceDate)
        let birthYear = input.birthYear ?? currentYear
        let age = currentYear - birthYear
        let weight = input.weightKilograms ?? 0
        let height = input.heightCentimeters ?? 0
        let basis = input.calculationBasis ?? .unspecified
        let formula: NutritionFormula
        let bmr: Double

        if let bodyFat = input.bodyFatPercentage {
            let leanMass = weight * (1 - bodyFat / 100)
            bmr = 370 + (21.6 * leanMass)
            formula = .katchMcArdle
        } else {
            let basisConstant = basis == .male ? 5.0 : -161.0
            bmr = (10 * weight) + (6.25 * height) - (5 * Double(age)) + basisConstant
            formula = .mifflinStJeor
        }

        let multiplier = activityMultiplier(for: input.activityLevel ?? .sedentary)
        let tdee = bmr * multiplier
        let adjustment = goalAdjustment(
            for: input.managementGoal ?? .maintenance,
            intensity: input.goalIntensity ?? .moderate
        )
        let adjustedEnergy = tdee * (1 + adjustment)
        let targetEnergy = input.managementGoal == .weightLoss ? max(adjustedEnergy, bmr) : adjustedEnergy
        let target = macronutrientTarget(
            energyKcal: targetEnergy,
            weightKilograms: weight,
            goal: input.managementGoal ?? .maintenance
        )

        return NutritionGoalCalculation(
            formula: formula,
            ageYears: age,
            basalMetabolicRateKcal: bmr,
            activityMultiplier: multiplier,
            totalDailyEnergyExpenditureKcal: tdee,
            goalAdjustmentRatio: adjustment,
            target: target
        )
    }

    static func validate(
        input: NutritionGoalInput,
        referenceDate: Date = .now,
        calendar: Calendar = .autoupdatingCurrent
    ) -> [ProfileValidationIssue] {
        var issues: [ProfileValidationIssue] = []
        let currentYear = calendar.component(.year, from: referenceDate)

        if input.calculationBasis == nil || input.calculationBasis == .unspecified {
            issues.append(.init(field: .calculationBasis, message: "계산 기준을 선택해 주세요."))
        }
        if let year = input.birthYear {
            let age = currentYear - year
            if !(1...120).contains(age) {
                issues.append(.init(field: .birthYear, message: "현재 기준 1~120세에 해당하는 출생연도를 입력해 주세요."))
            }
        } else {
            issues.append(.init(field: .birthYear, message: "출생연도를 입력해 주세요."))
        }
        validateRequired(input.heightCentimeters, range: 100...250, field: .height, name: "키", unit: "cm", issues: &issues)
        validateRequired(input.weightKilograms, range: 30...300, field: .weight, name: "체중", unit: "kg", issues: &issues)
        if input.activityLevel == nil {
            issues.append(.init(field: .activityLevel, message: "활동 수준을 선택해 주세요."))
        }
        if input.managementGoal == nil {
            issues.append(.init(field: .managementGoal, message: "관리 목표를 선택해 주세요."))
        }
        if input.goalIntensity == nil {
            issues.append(.init(field: .goalIntensity, message: "목표 강도를 선택해 주세요."))
        }
        validateOptional(input.bodyFatPercentage, range: 3...70, field: .bodyFatPercentage, message: "체지방률은 3~70% 범위로 입력해 주세요.", issues: &issues)
        validateOptional(input.skeletalMuscleMassKilograms, range: 1...150, field: .skeletalMuscleMass, message: "근육량은 1~150kg 범위로 입력해 주세요.", issues: &issues)
        validateOptional(input.targetWeightKilograms, range: 30...300, field: .targetWeight, message: "목표 체중은 30~300kg 범위로 입력해 주세요.", issues: &issues)
        validateOptionalInt(input.weeklyExerciseCount, range: 0...21, field: .weeklyExerciseCount, message: "운동 횟수는 주 0~21회 범위로 입력해 주세요.", issues: &issues)
        validateOptionalInt(input.weeklyExerciseMinutes, range: 0...2_100, field: .weeklyExerciseMinutes, message: "운동 시간은 주 0~2,100분 범위로 입력해 주세요.", issues: &issues)
        return issues
    }

    static func activityMultiplier(for level: ActivityLevel) -> Double {
        switch level {
        case .sedentary: 1.2
        case .lightlyActive: 1.375
        case .moderatelyActive: 1.55
        case .veryActive: 1.725
        case .extremelyActive: 1.9
        }
    }

    static func goalAdjustment(for goal: ManagementGoal, intensity: GoalIntensity) -> Double {
        let magnitude: Double
        switch intensity {
        case .relaxed: magnitude = 0.10
        case .moderate: magnitude = 0.15
        case .active: magnitude = 0.20
        }
        switch goal {
        case .weightLoss: return -magnitude
        case .muscleGain: return magnitude
        case .lightTracking, .balanced, .maintenance: return 0
        }
    }

    static func resolvedFoodEnergyKcal(
        providedEnergyKcal: Double?,
        carbohydrateGrams: Double,
        proteinGrams: Double,
        fatGrams: Double
    ) -> Double {
        if let providedEnergyKcal, providedEnergyKcal.isFinite, providedEnergyKcal >= 0 {
            return providedEnergyKcal
        }
        return NumericSanitizer.nonNegativeFinite(carbohydrateGrams) * 4
            + NumericSanitizer.nonNegativeFinite(proteinGrams) * 4
            + NumericSanitizer.nonNegativeFinite(fatGrams) * 9
    }

    private static func macronutrientTarget(
        energyKcal: Double,
        weightKilograms: Double,
        goal: ManagementGoal
    ) -> NutritionFacts {
        let proteinPerKilogram: Double
        switch goal {
        case .lightTracking: proteinPerKilogram = 1.2
        case .balanced, .maintenance: proteinPerKilogram = 1.6
        case .weightLoss: proteinPerKilogram = 1.8
        case .muscleGain: proteinPerKilogram = 2.0
        }
        let protein = weightKilograms * proteinPerKilogram
        let fat = energyKcal * 0.25 / 9
        let remainingEnergy = max(energyKcal - protein * 4 - fat * 9, 0)
        return NutritionFacts(
            energyKcal: energyKcal,
            carbohydrateGrams: remainingEnergy / 4,
            proteinGrams: protein,
            fatGrams: fat
        )
    }

    private static func validateRequired(
        _ value: Double?,
        range: ClosedRange<Double>,
        field: ProfileField,
        name: String,
        unit: String,
        issues: inout [ProfileValidationIssue]
    ) {
        guard let value else {
            issues.append(.init(field: field, message: "\(name)을 입력해 주세요."))
            return
        }
        guard value.isFinite, range.contains(value) else {
            issues.append(.init(field: field, message: "\(name)은 \(Int(range.lowerBound))~\(Int(range.upperBound))\(unit) 범위로 입력해 주세요."))
            return
        }
    }

    private static func validateOptional(
        _ value: Double?,
        range: ClosedRange<Double>,
        field: ProfileField,
        message: String,
        issues: inout [ProfileValidationIssue]
    ) {
        guard let value else { return }
        if !value.isFinite || !range.contains(value) {
            issues.append(.init(field: field, message: message))
        }
    }

    private static func validateOptionalInt(
        _ value: Int?,
        range: ClosedRange<Int>,
        field: ProfileField,
        message: String,
        issues: inout [ProfileValidationIssue]
    ) {
        guard let value else { return }
        if !range.contains(value) {
            issues.append(.init(field: field, message: message))
        }
    }
}
