import Foundation
import Observation

enum FoodInputField: Hashable {
    case destination
    case name
    case amount
    case servingCount
    case energy
    case carbohydrate
    case protein
    case fat
}

struct FoodInputIssue: Equatable {
    let field: FoodInputField
    let message: String
}

struct ValidatedManualFoodInput {
    let name: String
    let portion: PortionEstimate
    let nutrition: NutritionFacts
}

enum FoodSaveDestination: Equatable {
    case newMeal
    case existingMeal(UUID)
}

enum FoodEditorMode {
    case create(defaultDate: Date, existingMeals: [MealEntry], preselectedMeal: MealEntry?)
    case edit(food: FoodEntry)
}

struct FoodEditorPresentation: Identifiable {
    let id = UUID()
    let mode: FoodEditorMode
}

@MainActor
@Observable
final class FoodEditorViewModel {
    private let repository: SwiftDataRepository?
    private let mode: FoodEditorMode
    private let calendar: Calendar
    private let timeZone: TimeZone

    let existingMeals: [MealEntry]
    let isDestinationLocked: Bool
    var destination: FoodSaveDestination
    var name = ""
    var mealType: MealType = .snack
    var eatenAt: Date
    var amountText = ""
    var portionUnit: PortionUnit = .gram
    var servingCountText = "1"
    var energyText = ""
    var carbohydrateText = ""
    var proteinText = ""
    var fatText = ""
    private(set) var issues: [FoodInputIssue] = []
    private(set) var isSaving = false
    private(set) var didSave = false
    private(set) var saveErrorMessage: String?

    init(
        repository: SwiftDataRepository?,
        mode: FoodEditorMode,
        calendar: Calendar = .autoupdatingCurrent,
        timeZone: TimeZone = .autoupdatingCurrent
    ) {
        self.repository = repository
        self.mode = mode
        self.calendar = calendar
        self.timeZone = timeZone

        switch mode {
        case .create(let defaultDate, let meals, let preselectedMeal):
            existingMeals = meals.sorted { $0.eatenAt < $1.eatenAt }
            isDestinationLocked = preselectedMeal != nil
            destination = preselectedMeal.map { .existingMeal($0.id) } ?? .newMeal
            eatenAt = preselectedMeal?.eatenAt ?? defaultDate
            mealType = preselectedMeal?.mealType ?? .snack
        case .edit(let food):
            existingMeals = []
            isDestinationLocked = true
            destination = .newMeal
            eatenAt = food.meal?.eatenAt ?? .now
            mealType = food.meal?.mealType ?? .snack
            name = food.name
            amountText = Self.text(food.portion.estimatedAmount)
            portionUnit = food.portion.unit
            servingCountText = Self.text(food.portion.count)
            energyText = Self.text(food.nutritionSnapshot.energyKcal)
            carbohydrateText = Self.text(food.nutritionSnapshot.carbohydrateGrams)
            proteinText = Self.text(food.nutritionSnapshot.proteinGrams)
            fatText = Self.text(food.nutritionSnapshot.fatGrams)
        }
    }

    var isEditing: Bool {
        if case .edit = mode { return true }
        return false
    }

    var selectedMeal: MealEntry? {
        guard case .existingMeal(let id) = destination else { return nil }
        return existingMeals.first { $0.id == id }
    }

    func message(for field: FoodInputField) -> String? {
        issues.first(where: { $0.field == field })?.message
    }

    func validatedInput() -> ValidatedManualFoodInput? {
        var newIssues: [FoodInputIssue] = []
        if case .existingMeal = destination, selectedMeal == nil, !isEditing {
            newIssues.append(.init(field: .destination, message: "음식을 추가할 식사를 선택해 주세요."))
        }
        let cleanedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleanedName.isEmpty {
            newIssues.append(.init(field: .name, message: "음식 이름을 입력해 주세요."))
        }
        let amount = parsePositive(amountText, field: .amount, name: "중량 또는 용량", issues: &newIssues)
        let count = parsePositive(servingCountText, field: .servingCount, name: "개수 또는 제공량", issues: &newIssues)
        let energy = parseNonNegative(energyText, field: .energy, name: "칼로리", issues: &newIssues)
        let carbohydrate = parseNonNegative(carbohydrateText, field: .carbohydrate, name: "탄수화물", issues: &newIssues)
        let protein = parseNonNegative(proteinText, field: .protein, name: "단백질", issues: &newIssues)
        let fat = parseNonNegative(fatText, field: .fat, name: "지방", issues: &newIssues)
        issues = newIssues

        guard newIssues.isEmpty, let amount, let count, let energy, let carbohydrate, let protein, let fat else { return nil }
        return ValidatedManualFoodInput(
            name: cleanedName,
            portion: PortionEstimate(
                estimatedAmount: amount,
                minimumAmount: amount,
                maximumAmount: amount,
                unit: portionUnit,
                count: count,
                servingDescription: count == 1 ? "1회 제공량" : "\(Self.text(count))회 제공량"
            ),
            nutrition: NutritionFacts(
                energyKcal: energy,
                carbohydrateGrams: carbohydrate,
                proteinGrams: protein,
                fatGrams: fat
            )
        )
    }

    @discardableResult
    func save() -> Bool {
        guard !isSaving, !didSave, let input = validatedInput() else { return false }
        guard let repository else {
            saveErrorMessage = "Preview에서는 저장할 수 없어요."
            return false
        }
        isSaving = true
        saveErrorMessage = nil
        defer { isSaving = false }

        do {
            switch mode {
            case .create:
                let food = makeFood(from: input)
                switch destination {
                case .newMeal:
                    let meal = MealEntry(
                        eatenAt: eatenAt,
                        mealType: mealType,
                        foods: [food],
                        calendar: calendar,
                        timeZone: timeZone
                    )
                    try repository.insertMeal(meal)
                case .existingMeal:
                    guard let selectedMeal else { return false }
                    try repository.insertFood(food, into: selectedMeal)
                }
            case .edit(let food):
                food.updateName(input.name)
                food.updatePortion(input.portion)
                food.updateNutritionSnapshot(input.nutrition)
                try repository.saveChanges()
            }
            didSave = true
            return true
        } catch {
            saveErrorMessage = "음식 기록을 저장하지 못했어요. 다시 시도해 주세요."
            return false
        }
    }

    private func makeFood(from input: ValidatedManualFoodInput) -> FoodEntry {
        FoodEntry(
            name: input.name,
            portion: input.portion,
            nutritionSnapshot: input.nutrition,
            nutritionSource: .manual,
            isNutritionOverridden: true,
            isUserEdited: true
        )
    }

    private func parsePositive(_ text: String, field: FoodInputField, name: String, issues: inout [FoodInputIssue]) -> Double? {
        guard let value = parse(text), value > 0, value <= 100_000 else {
            issues.append(.init(field: field, message: "\(name)은 0보다 큰 유효한 숫자로 입력해 주세요."))
            return nil
        }
        return value
    }

    private func parseNonNegative(_ text: String, field: FoodInputField, name: String, issues: inout [FoodInputIssue]) -> Double? {
        guard let value = parse(text), value >= 0, value <= 100_000 else {
            issues.append(.init(field: field, message: "\(name)은 0 이상의 유효한 숫자로 입력해 주세요."))
            return nil
        }
        return value
    }

    private func parse(_ text: String) -> Double? {
        let normalized = text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: ".")
        guard let value = Double(normalized), value.isFinite else { return nil }
        return value
    }

    private static func text(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...2)).grouping(.never))
    }
}
