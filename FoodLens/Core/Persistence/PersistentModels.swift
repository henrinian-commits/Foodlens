import Foundation
import SwiftData

@Model
final class UserProfile {
    @Attribute(.unique) var id: UUID
    private(set) var calculationBasisRawValue: String
    private(set) var birthYear: Int?
    private(set) var heightCentimeters: Double?
    private(set) var weightKilograms: Double?
    private(set) var activityLevelRawValue: String
    private(set) var managementGoalRawValue: String
    private(set) var goalIntensityRawValue: String
    private(set) var bodyFatPercentage: Double?
    private(set) var skeletalMuscleMassKilograms: Double?
    private(set) var targetWeightKilograms: Double?
    private(set) var weeklyExerciseCount: Int?
    private(set) var weeklyExerciseMinutes: Int?
    private(set) var allergies: [String]
    private(set) var dietaryPreferenceRawValue: String
    private(set) var avoidedFoods: [String]
    private(set) var createdAt: Date
    private(set) var updatedAt: Date

    var calculationBasis: CalculationBasis {
        CalculationBasis(rawValue: calculationBasisRawValue) ?? .unspecified
    }

    var activityLevel: ActivityLevel {
        ActivityLevel(rawValue: activityLevelRawValue) ?? .sedentary
    }

    var managementGoal: ManagementGoal {
        ManagementGoal(rawValue: managementGoalRawValue) ?? .lightTracking
    }

    var goalIntensity: GoalIntensity {
        GoalIntensity(rawValue: goalIntensityRawValue) ?? .moderate
    }

    var dietaryPreference: DietaryPreference {
        DietaryPreference(rawValue: dietaryPreferenceRawValue) ?? .none
    }

    init(
        id: UUID = UUID(),
        calculationBasis: CalculationBasis = .unspecified,
        birthYear: Int? = nil,
        heightCentimeters: Double? = nil,
        weightKilograms: Double? = nil,
        activityLevel: ActivityLevel = .sedentary,
        managementGoal: ManagementGoal = .lightTracking,
        goalIntensity: GoalIntensity = .moderate,
        bodyFatPercentage: Double? = nil,
        skeletalMuscleMassKilograms: Double? = nil,
        targetWeightKilograms: Double? = nil,
        weeklyExerciseCount: Int? = nil,
        weeklyExerciseMinutes: Int? = nil,
        allergies: [String] = [],
        dietaryPreference: DietaryPreference = .none,
        avoidedFoods: [String] = [],
        now: Date = .now
    ) {
        self.id = id
        self.calculationBasisRawValue = calculationBasis.rawValue
        self.birthYear = birthYear
        self.heightCentimeters = NumericSanitizer.optionalRange(heightCentimeters, range: 50...300)
        self.weightKilograms = NumericSanitizer.optionalRange(weightKilograms, range: 10...500)
        self.activityLevelRawValue = activityLevel.rawValue
        self.managementGoalRawValue = managementGoal.rawValue
        self.goalIntensityRawValue = goalIntensity.rawValue
        self.bodyFatPercentage = NumericSanitizer.optionalRange(bodyFatPercentage, range: 0...100)
        self.skeletalMuscleMassKilograms = NumericSanitizer.optionalNonNegativeFinite(skeletalMuscleMassKilograms)
        self.targetWeightKilograms = NumericSanitizer.optionalRange(targetWeightKilograms, range: 10...500)
        self.weeklyExerciseCount = weeklyExerciseCount.map { max($0, 0) }
        self.weeklyExerciseMinutes = weeklyExerciseMinutes.map { max($0, 0) }
        self.allergies = Self.cleaned(allergies)
        self.dietaryPreferenceRawValue = dietaryPreference.rawValue
        self.avoidedFoods = Self.cleaned(avoidedFoods)
        self.createdAt = now
        self.updatedAt = now
    }

    func updateBodyMetrics(
        heightCentimeters: Double?,
        weightKilograms: Double?,
        bodyFatPercentage: Double?,
        skeletalMuscleMassKilograms: Double?,
        now: Date = .now
    ) {
        self.heightCentimeters = NumericSanitizer.optionalRange(heightCentimeters, range: 50...300)
        self.weightKilograms = NumericSanitizer.optionalRange(weightKilograms, range: 10...500)
        self.bodyFatPercentage = NumericSanitizer.optionalRange(bodyFatPercentage, range: 0...100)
        self.skeletalMuscleMassKilograms = NumericSanitizer.optionalNonNegativeFinite(skeletalMuscleMassKilograms)
        updatedAt = now
    }

    private static func cleaned(_ values: [String]) -> [String] {
        values.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }
}

@Model
final class NutritionGoal {
    @Attribute(.unique) var id: UUID
    private(set) var effectiveFrom: Date
    private(set) var formulaRawValue: String
    private(set) var basalMetabolicRateKcal: Double?
    private(set) var totalDailyEnergyExpenditureKcal: Double?
    private var targetEnergyKcal: Double
    private var targetCarbohydrateGrams: Double
    private var targetProteinGrams: Double
    private var targetFatGrams: Double
    private(set) var isCustom: Bool
    private(set) var createdAt: Date
    private(set) var updatedAt: Date

    var formula: NutritionFormula {
        NutritionFormula(rawValue: formulaRawValue) ?? .unavailable
    }

    var target: NutritionFacts {
        NutritionFacts(
            energyKcal: targetEnergyKcal,
            carbohydrateGrams: targetCarbohydrateGrams,
            proteinGrams: targetProteinGrams,
            fatGrams: targetFatGrams
        )
    }

    init(
        id: UUID = UUID(),
        effectiveFrom: Date = .now,
        formula: NutritionFormula,
        basalMetabolicRateKcal: Double? = nil,
        totalDailyEnergyExpenditureKcal: Double? = nil,
        target: NutritionFacts,
        isCustom: Bool = false,
        now: Date = .now
    ) {
        self.id = id
        self.effectiveFrom = effectiveFrom
        self.formulaRawValue = formula.rawValue
        self.basalMetabolicRateKcal = NumericSanitizer.optionalNonNegativeFinite(basalMetabolicRateKcal)
        self.totalDailyEnergyExpenditureKcal = NumericSanitizer.optionalNonNegativeFinite(totalDailyEnergyExpenditureKcal)
        self.targetEnergyKcal = target.energyKcal
        self.targetCarbohydrateGrams = target.carbohydrateGrams
        self.targetProteinGrams = target.proteinGrams
        self.targetFatGrams = target.fatGrams
        self.isCustom = isCustom
        self.createdAt = now
        self.updatedAt = now
    }

    func updateTarget(_ target: NutritionFacts, isCustom: Bool, now: Date = .now) {
        targetEnergyKcal = target.energyKcal
        targetCarbohydrateGrams = target.carbohydrateGrams
        targetProteinGrams = target.proteinGrams
        targetFatGrams = target.fatGrams
        self.isCustom = isCustom
        updatedAt = now
    }
}

@Model
final class MealEntry {
    @Attribute(.unique) var id: UUID
    private(set) var eatenAt: Date
    private(set) var localDayKey: String
    private(set) var timeZoneIdentifier: String
    private(set) var calendarIdentifier: String
    private(set) var mealTypeRawValue: String
    private(set) var note: String
    private(set) var photoRelativePath: String?
    private(set) var sourceAnalysisID: UUID?
    private(set) var createdAt: Date
    private(set) var updatedAt: Date
    @Relationship(deleteRule: .cascade, inverse: \FoodEntry.meal)
    var foods: [FoodEntry]

    var mealType: MealType {
        MealType(rawValue: mealTypeRawValue) ?? .snack
    }

    var nutritionTotal: NutritionFacts {
        foods.reduce(.zero) { $0.adding($1.nutritionSnapshot) }
    }

    init(
        id: UUID = UUID(),
        eatenAt: Date = .now,
        mealType: MealType,
        note: String = "",
        photoRelativePath: String? = nil,
        sourceAnalysisID: UUID? = nil,
        foods: [FoodEntry] = [],
        calendar: Calendar = .autoupdatingCurrent,
        timeZone: TimeZone = .autoupdatingCurrent,
        now: Date = .now
    ) {
        self.id = id
        self.eatenAt = eatenAt
        self.localDayKey = LocalDayKey.make(for: eatenAt, calendar: calendar, timeZone: timeZone)
        self.timeZoneIdentifier = timeZone.identifier
        self.calendarIdentifier = String(describing: calendar.identifier)
        self.mealTypeRawValue = mealType.rawValue
        self.note = note
        self.photoRelativePath = photoRelativePath
        self.sourceAnalysisID = sourceAnalysisID
        self.createdAt = now
        self.updatedAt = now
        self.foods = foods
    }

    func updateDate(
        _ date: Date,
        calendar: Calendar = .autoupdatingCurrent,
        timeZone: TimeZone = .autoupdatingCurrent,
        now: Date = .now
    ) {
        eatenAt = date
        localDayKey = LocalDayKey.make(for: date, calendar: calendar, timeZone: timeZone)
        timeZoneIdentifier = timeZone.identifier
        calendarIdentifier = String(describing: calendar.identifier)
        updatedAt = now
    }

    func updateDetails(
        mealType: MealType,
        eatenAt: Date,
        note: String,
        calendar: Calendar = .autoupdatingCurrent,
        timeZone: TimeZone = .autoupdatingCurrent,
        now: Date = .now
    ) {
        mealTypeRawValue = mealType.rawValue
        self.note = note.trimmingCharacters(in: .whitespacesAndNewlines)
        updateDate(eatenAt, calendar: calendar, timeZone: timeZone, now: now)
    }

    func addFood(_ food: FoodEntry, now: Date = .now) {
        guard !foods.contains(where: { $0.id == food.id }) else { return }
        foods.append(food)
        updatedAt = now
    }

    func removeFood(_ food: FoodEntry, now: Date = .now) {
        foods.removeAll { $0.id == food.id }
        updatedAt = now
    }
}

@Model
final class FoodEntry {
    @Attribute(.unique) var id: UUID
    private(set) var name: String
    private(set) var category: String?
    private(set) var preparation: String?
    private(set) var majorIngredients: [String]
    private var estimatedAmount: Double
    private var minimumAmount: Double
    private var maximumAmount: Double
    private var portionUnitRawValue: String
    private var servingCount: Double
    private var servingDescription: String
    private var energyKcalSnapshot: Double
    private var carbohydrateGramsSnapshot: Double
    private var proteinGramsSnapshot: Double
    private var fatGramsSnapshot: Double
    private(set) var nutritionSourceRawValue: String
    private(set) var sourceReferenceID: String?
    private(set) var sourceDisplayName: String?
    private(set) var analysisConfidence: Double?
    private(set) var isNutritionOverridden: Bool
    private(set) var isUserEdited: Bool
    private(set) var createdAt: Date
    private(set) var updatedAt: Date
    var meal: MealEntry?

    var nutritionSource: NutritionSource {
        NutritionSource(rawValue: nutritionSourceRawValue) ?? .manual
    }

    var portion: PortionEstimate {
        PortionEstimate(
            estimatedAmount: estimatedAmount,
            minimumAmount: minimumAmount,
            maximumAmount: maximumAmount,
            unit: PortionUnit(rawValue: portionUnitRawValue) ?? .gram,
            count: servingCount,
            servingDescription: servingDescription
        )
    }

    var nutritionSnapshot: NutritionFacts {
        NutritionFacts(
            energyKcal: energyKcalSnapshot,
            carbohydrateGrams: carbohydrateGramsSnapshot,
            proteinGrams: proteinGramsSnapshot,
            fatGrams: fatGramsSnapshot
        )
    }

    init(
        id: UUID = UUID(),
        name: String,
        category: String? = nil,
        preparation: String? = nil,
        majorIngredients: [String] = [],
        portion: PortionEstimate,
        nutritionSnapshot: NutritionFacts,
        nutritionSource: NutritionSource,
        sourceReferenceID: String? = nil,
        sourceDisplayName: String? = nil,
        analysisConfidence: Double? = nil,
        isNutritionOverridden: Bool = false,
        isUserEdited: Bool = false,
        now: Date = .now
    ) {
        self.id = id
        let cleanedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        self.name = cleanedName.isEmpty ? "이름 없는 음식" : cleanedName
        self.category = category
        self.preparation = preparation
        self.majorIngredients = majorIngredients
        self.estimatedAmount = portion.estimatedAmount
        self.minimumAmount = portion.minimumAmount
        self.maximumAmount = portion.maximumAmount
        self.portionUnitRawValue = portion.unit.rawValue
        self.servingCount = portion.count
        self.servingDescription = portion.servingDescription
        self.energyKcalSnapshot = nutritionSnapshot.energyKcal
        self.carbohydrateGramsSnapshot = nutritionSnapshot.carbohydrateGrams
        self.proteinGramsSnapshot = nutritionSnapshot.proteinGrams
        self.fatGramsSnapshot = nutritionSnapshot.fatGrams
        self.nutritionSourceRawValue = nutritionSource.rawValue
        self.sourceReferenceID = sourceReferenceID
        self.sourceDisplayName = sourceDisplayName
        self.analysisConfidence = NumericSanitizer.confidence(analysisConfidence)
        self.isNutritionOverridden = isNutritionOverridden
        self.isUserEdited = isUserEdited
        self.createdAt = now
        self.updatedAt = now
    }

    func updatePortion(_ portion: PortionEstimate, now: Date = .now) {
        estimatedAmount = portion.estimatedAmount
        minimumAmount = portion.minimumAmount
        maximumAmount = portion.maximumAmount
        portionUnitRawValue = portion.unit.rawValue
        servingCount = portion.count
        servingDescription = portion.servingDescription
        isUserEdited = true
        updatedAt = now
    }

    func updateName(_ name: String, now: Date = .now) {
        let cleaned = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return }
        self.name = cleaned
        isUserEdited = true
        updatedAt = now
    }

    func updateNutritionSnapshot(
        _ facts: NutritionFacts,
        overridden: Bool = true,
        now: Date = .now
    ) {
        energyKcalSnapshot = facts.energyKcal
        carbohydrateGramsSnapshot = facts.carbohydrateGrams
        proteinGramsSnapshot = facts.proteinGrams
        fatGramsSnapshot = facts.fatGrams
        isNutritionOverridden = overridden
        isUserEdited = true
        updatedAt = now
    }
}

@Model
final class AppSettings {
    @Attribute(.unique) var id: UUID
    private(set) var isOnboardingComplete: Bool
    private(set) var shouldRetainMealPhotos: Bool
    private(set) var analysisConsentVersion: String?
    private(set) var analysisConsentDate: Date?
    private(set) var createdAt: Date
    private(set) var updatedAt: Date

    init(
        id: UUID = UUID(),
        isOnboardingComplete: Bool = false,
        shouldRetainMealPhotos: Bool = false,
        analysisConsentVersion: String? = nil,
        analysisConsentDate: Date? = nil,
        now: Date = .now
    ) {
        self.id = id
        self.isOnboardingComplete = isOnboardingComplete
        self.shouldRetainMealPhotos = shouldRetainMealPhotos
        self.analysisConsentVersion = analysisConsentVersion
        self.analysisConsentDate = analysisConsentDate
        self.createdAt = now
        self.updatedAt = now
    }

    func updatePhotoRetention(_ shouldRetain: Bool, now: Date = .now) {
        shouldRetainMealPhotos = shouldRetain
        updatedAt = now
    }

    func markOnboardingComplete(now: Date = .now) {
        isOnboardingComplete = true
        updatedAt = now
    }
}
