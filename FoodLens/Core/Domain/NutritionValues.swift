import Foundation

struct NutritionFacts: Codable, Hashable, Sendable {
    let energyKcal: Double
    let carbohydrateGrams: Double
    let proteinGrams: Double
    let fatGrams: Double

    init(
        energyKcal: Double,
        carbohydrateGrams: Double,
        proteinGrams: Double,
        fatGrams: Double
    ) {
        self.energyKcal = NumericSanitizer.nonNegativeFinite(energyKcal)
        self.carbohydrateGrams = NumericSanitizer.nonNegativeFinite(carbohydrateGrams)
        self.proteinGrams = NumericSanitizer.nonNegativeFinite(proteinGrams)
        self.fatGrams = NumericSanitizer.nonNegativeFinite(fatGrams)
    }

    static let zero = NutritionFacts(
        energyKcal: 0,
        carbohydrateGrams: 0,
        proteinGrams: 0,
        fatGrams: 0
    )

    func adding(_ other: NutritionFacts) -> NutritionFacts {
        NutritionFacts(
            energyKcal: energyKcal + other.energyKcal,
            carbohydrateGrams: carbohydrateGrams + other.carbohydrateGrams,
            proteinGrams: proteinGrams + other.proteinGrams,
            fatGrams: fatGrams + other.fatGrams
        )
    }

    func scaled(by factor: Double) -> NutritionFacts {
        let safeFactor = NumericSanitizer.nonNegativeFinite(factor)
        return NutritionFacts(
            energyKcal: energyKcal * safeFactor,
            carbohydrateGrams: carbohydrateGrams * safeFactor,
            proteinGrams: proteinGrams * safeFactor,
            fatGrams: fatGrams * safeFactor
        )
    }
}

struct PortionEstimate: Codable, Hashable, Sendable {
    let estimatedAmount: Double
    let minimumAmount: Double
    let maximumAmount: Double
    let unit: PortionUnit
    let count: Double
    let servingDescription: String

    init(
        estimatedAmount: Double,
        minimumAmount: Double,
        maximumAmount: Double,
        unit: PortionUnit,
        count: Double = 1,
        servingDescription: String = ""
    ) {
        let estimate = NumericSanitizer.nonNegativeFinite(estimatedAmount)
        let minimum = NumericSanitizer.nonNegativeFinite(minimumAmount)
        let maximum = NumericSanitizer.nonNegativeFinite(maximumAmount)

        self.estimatedAmount = estimate
        self.minimumAmount = min(minimum, estimate)
        self.maximumAmount = max(maximum, estimate)
        self.unit = unit
        self.count = NumericSanitizer.positiveFinite(count)
        self.servingDescription = servingDescription
    }
}

struct DailyNutritionSummary: Hashable, Sendable {
    let localDayKey: String
    let total: NutritionFacts
    let target: NutritionFacts?
    let mealCount: Int

    init(localDayKey: String, total: NutritionFacts, target: NutritionFacts?, mealCount: Int) {
        self.localDayKey = localDayKey
        self.total = total
        self.target = target
        self.mealCount = max(mealCount, 0)
    }

    var remaining: NutritionFacts? {
        target.map {
            NutritionFacts(
                energyKcal: max($0.energyKcal - total.energyKcal, 0),
                carbohydrateGrams: max($0.carbohydrateGrams - total.carbohydrateGrams, 0),
                proteinGrams: max($0.proteinGrams - total.proteinGrams, 0),
                fatGrams: max($0.fatGrams - total.fatGrams, 0)
            )
        }
    }

    var excess: NutritionFacts? {
        target.map {
            NutritionFacts(
                energyKcal: max(total.energyKcal - $0.energyKcal, 0),
                carbohydrateGrams: max(total.carbohydrateGrams - $0.carbohydrateGrams, 0),
                proteinGrams: max(total.proteinGrams - $0.proteinGrams, 0),
                fatGrams: max(total.fatGrams - $0.fatGrams, 0)
            )
        }
    }

    var energyProgress: Double? {
        guard let target, target.energyKcal > 0 else { return nil }
        return total.energyKcal / target.energyKcal
    }
}

enum DailyNutritionCalculator {
    static func calculate(
        for date: Date,
        meals: [MealEntry],
        goal: NutritionGoal?,
        calendar: Calendar = .autoupdatingCurrent,
        timeZone: TimeZone = .autoupdatingCurrent
    ) -> DailyNutritionSummary {
        let dayKey = LocalDayKey.make(for: date, calendar: calendar, timeZone: timeZone)
        let dayMeals = meals.filter { $0.localDayKey == dayKey }
        let total = dayMeals.reduce(NutritionFacts.zero) {
            $0.adding($1.nutritionTotal)
        }
        return DailyNutritionSummary(
            localDayKey: dayKey,
            total: total,
            target: goal?.target,
            mealCount: dayMeals.count
        )
    }
}

struct WeeklyNutritionSummary: Hashable, Sendable {
    let weekStart: Date
    let weekEnd: Date
    let dailyAverage: NutritionFacts
    let recordedDayCount: Int
    let targetMetDayCount: Int
    let mealRecordCount: Int
    let mostFrequentFoodName: String?

    init(
        weekStart: Date,
        weekEnd: Date,
        dailyAverage: NutritionFacts,
        recordedDayCount: Int,
        targetMetDayCount: Int,
        mealRecordCount: Int,
        mostFrequentFoodName: String?
    ) {
        self.weekStart = min(weekStart, weekEnd)
        self.weekEnd = max(weekStart, weekEnd)
        self.dailyAverage = dailyAverage
        self.recordedDayCount = max(recordedDayCount, 0)
        self.targetMetDayCount = max(targetMetDayCount, 0)
        self.mealRecordCount = max(mealRecordCount, 0)
        self.mostFrequentFoodName = mostFrequentFoodName
    }
}
