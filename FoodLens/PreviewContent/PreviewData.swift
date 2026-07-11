import Foundation
import SwiftData

@MainActor
enum PreviewData {
    static var sampleMeal: MealEntry {
        let descriptor = FetchDescriptor<MealEntry>(sortBy: [SortDescriptor(\.eatenAt)])
        let meals = try? container.mainContext.fetch(descriptor)
        guard let meal = meals?.first else {
            fatalError("Preview meal is missing")
        }
        return meal
    }

    static let emptyContainer: ModelContainer = {
        do {
            return try ModelContainerFactory.makeInMemory()
        } catch {
            fatalError("Preview container creation failed: \(error)")
        }
    }()

    static let container: ModelContainer = {
        do {
            let container = try ModelContainerFactory.makeInMemory()
            let context = container.mainContext

            let profile = UserProfile(
                calculationBasis: .female,
                birthYear: 1993,
                heightCentimeters: 165,
                weightKilograms: 58,
                activityLevel: .moderatelyActive,
                managementGoal: .balanced
            )
            let goal = NutritionGoal(
                formula: .mifflinStJeor,
                basalMetabolicRateKcal: 1_320,
                totalDailyEnergyExpenditureKcal: 2_046,
                target: NutritionFacts(
                    energyKcal: 2_000,
                    carbohydrateGrams: 250,
                    proteinGrams: 110,
                    fatGrams: 62
                )
            )
            let rice = FoodEntry(
                name: "잡곡밥",
                portion: PortionEstimate(
                    estimatedAmount: 200,
                    minimumAmount: 180,
                    maximumAmount: 220,
                    unit: .gram,
                    servingDescription: "1공기"
                ),
                nutritionSnapshot: NutritionFacts(
                    energyKcal: 310,
                    carbohydrateGrams: 66,
                    proteinGrams: 7,
                    fatGrams: 2
                ),
                nutritionSource: .seed,
                sourceReferenceID: "seed-mixed-rice"
            )
            let meal = MealEntry(mealType: .lunch, foods: [rice])
            let settings = AppSettings(isOnboardingComplete: true)

            context.insert(profile)
            context.insert(goal)
            context.insert(meal)
            context.insert(settings)
            try context.save()
            return container
        } catch {
            fatalError("Preview ModelContainer creation failed: \(error)")
        }
    }()
}
