import Foundation
import SwiftData

@MainActor
protocol UserProfileRepository: AnyObject {
    func fetchUserProfile() throws -> UserProfile?
    func insertUserProfile(_ profile: UserProfile) throws
    func deleteUserProfile(_ profile: UserProfile) throws
}

@MainActor
protocol NutritionGoalRepository: AnyObject {
    func fetchCurrentGoal(on date: Date) throws -> NutritionGoal?
    func insertNutritionGoal(_ goal: NutritionGoal) throws
    func deleteNutritionGoal(_ goal: NutritionGoal) throws
}

@MainActor
protocol MealRepository: AnyObject {
    func fetchMeal(id: UUID) throws -> MealEntry?
    func fetchMeals(
        on date: Date,
        calendar: Calendar,
        timeZone: TimeZone
    ) throws -> [MealEntry]
    func insertMeal(_ meal: MealEntry) throws
    func insertFood(_ food: FoodEntry, into meal: MealEntry) throws
    func insertFoods(_ foods: [FoodEntry], into meal: MealEntry) throws
    func deleteMeal(_ meal: MealEntry) throws
    func deleteFood(_ food: FoodEntry, from meal: MealEntry) throws
    func saveChanges() throws
}

@MainActor
protocol AppSettingsRepository: AnyObject {
    func fetchAppSettings() throws -> AppSettings?
    func insertAppSettings(_ settings: AppSettings) throws
    func deleteAppSettings(_ settings: AppSettings) throws
    func completeOnboarding(profile: UserProfile, goal: NutritionGoal) throws
    func skipOnboarding() throws
}

@MainActor
final class SwiftDataRepository:
    UserProfileRepository,
    NutritionGoalRepository,
    MealRepository,
    AppSettingsRepository {

    private let modelContext: ModelContext

    init(modelContext: ModelContext) {
        self.modelContext = modelContext
    }

    func fetchUserProfile() throws -> UserProfile? {
        var descriptor = FetchDescriptor<UserProfile>(
            sortBy: [SortDescriptor(\.updatedAt, order: .reverse)]
        )
        descriptor.fetchLimit = 1
        return try modelContext.fetch(descriptor).first
    }

    func insertUserProfile(_ profile: UserProfile) throws {
        modelContext.insert(profile)
        try modelContext.save()
    }

    func deleteUserProfile(_ profile: UserProfile) throws {
        modelContext.delete(profile)
        try modelContext.save()
    }

    func fetchCurrentGoal(on date: Date) throws -> NutritionGoal? {
        var descriptor = FetchDescriptor<NutritionGoal>(
            predicate: #Predicate { $0.effectiveFrom <= date },
            sortBy: [SortDescriptor(\.effectiveFrom, order: .reverse)]
        )
        descriptor.fetchLimit = 1
        return try modelContext.fetch(descriptor).first
    }

    func insertNutritionGoal(_ goal: NutritionGoal) throws {
        modelContext.insert(goal)
        try modelContext.save()
    }

    func deleteNutritionGoal(_ goal: NutritionGoal) throws {
        modelContext.delete(goal)
        try modelContext.save()
    }

    func fetchMeal(id: UUID) throws -> MealEntry? {
        var descriptor = FetchDescriptor<MealEntry>(
            predicate: #Predicate { $0.id == id }
        )
        descriptor.fetchLimit = 1
        return try modelContext.fetch(descriptor).first
    }

    func fetchMeals(
        on date: Date,
        calendar: Calendar = .autoupdatingCurrent,
        timeZone: TimeZone = .autoupdatingCurrent
    ) throws -> [MealEntry] {
        let dayKey = LocalDayKey.make(for: date, calendar: calendar, timeZone: timeZone)
        let descriptor = FetchDescriptor<MealEntry>(
            predicate: #Predicate { $0.localDayKey == dayKey },
            sortBy: [SortDescriptor(\.eatenAt)]
        )
        return try modelContext.fetch(descriptor)
    }

    func insertMeal(_ meal: MealEntry) throws {
        modelContext.insert(meal)
        try modelContext.save()
    }

    func insertFood(_ food: FoodEntry, into meal: MealEntry) throws {
        modelContext.insert(food)
        meal.addFood(food)
        try modelContext.save()
    }

    func insertFoods(_ foods: [FoodEntry], into meal: MealEntry) throws {
        for food in foods {
            modelContext.insert(food)
            meal.addFood(food)
        }
        try modelContext.save()
    }

    func deleteMeal(_ meal: MealEntry) throws {
        modelContext.delete(meal)
        try modelContext.save()
    }

    func deleteFood(_ food: FoodEntry, from meal: MealEntry) throws {
        meal.removeFood(food)
        modelContext.delete(food)
        if meal.foods.isEmpty {
            modelContext.delete(meal)
        }
        try modelContext.save()
    }

    func fetchAppSettings() throws -> AppSettings? {
        var descriptor = FetchDescriptor<AppSettings>(
            sortBy: [SortDescriptor(\.updatedAt, order: .reverse)]
        )
        descriptor.fetchLimit = 1
        return try modelContext.fetch(descriptor).first
    }

    func insertAppSettings(_ settings: AppSettings) throws {
        modelContext.insert(settings)
        try modelContext.save()
    }

    func deleteAppSettings(_ settings: AppSettings) throws {
        modelContext.delete(settings)
        try modelContext.save()
    }

    func completeOnboarding(profile: UserProfile, goal: NutritionGoal) throws {
        modelContext.insert(profile)
        modelContext.insert(goal)
        let settings = try fetchAppSettings() ?? AppSettings()
        if settings.modelContext == nil {
            modelContext.insert(settings)
        }
        settings.markOnboardingComplete()
        try modelContext.save()
    }

    func skipOnboarding() throws {
        let settings = try fetchAppSettings() ?? AppSettings()
        if settings.modelContext == nil {
            modelContext.insert(settings)
        }
        settings.markOnboardingComplete()
        try modelContext.save()
    }

    func saveChanges() throws {
        guard modelContext.hasChanges else { return }
        try modelContext.save()
    }
}
