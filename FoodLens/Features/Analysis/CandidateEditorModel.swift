import Foundation
import Observation

@MainActor
@Observable
final class CandidateEditorModel {
    let id: UUID
    var name: String
    var amount: String
    var minimum: String
    var maximum: String
    var unit: PortionUnit
    var count: String
    var energy: String
    var carbohydrate: String
    var protein: String
    var fat: String
    private let original: FoodCandidate
    private(set) var errorMessage: String?

    init(candidate: FoodCandidate) {
        original = candidate; id = candidate.id; name = candidate.name
        amount = Self.text(candidate.portion.estimatedAmount)
        minimum = Self.text(candidate.portion.minimumAmount)
        maximum = Self.text(candidate.portion.maximumAmount)
        unit = candidate.portion.unit; count = Self.text(candidate.portion.count)
        energy = Self.text(candidate.nutrition.energyKcal)
        carbohydrate = Self.text(candidate.nutrition.carbohydrateGrams)
        protein = Self.text(candidate.nutrition.proteinGrams); fat = Self.text(candidate.nutrition.fatGrams)
    }

    func candidate() -> FoodCandidate? {
        let cleanedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanedName.isEmpty else { errorMessage = "음식 이름을 입력해 주세요."; return nil }
        guard let amount = number(amount), let minimum = number(minimum), let maximum = number(maximum),
              let count = number(count), count > 0, let energy = number(energy),
              let carbohydrate = number(carbohydrate), let protein = number(protein), let fat = number(fat) else {
            errorMessage = "음수, NaN, 무한대가 아닌 유효한 숫자를 입력해 주세요."; return nil
        }
        guard minimum <= amount, amount <= maximum else {
            errorMessage = "최소값 ≤ 예상값 ≤ 최대값이어야 해요."; return nil
        }
        var edited = original
        edited.name = cleanedName
        edited.searchName = cleanedName
        edited.searchTerms = [cleanedName]
        edited.portion = PortionEstimate(estimatedAmount: amount, minimumAmount: minimum,
            maximumAmount: maximum, unit: unit, count: count, servingDescription: original.portion.servingDescription)
        edited.nutrition = NutritionFacts(energyKcal: energy, carbohydrateGrams: carbohydrate,
            proteinGrams: protein, fatGrams: fat)
        edited.nutritionSource = .manual
        edited.nutritionState = .manual
        edited.nutritionMatches = []
        edited.nutritionMetadata = nil
        edited.nutritionErrorMessage = nil
        edited.isUserEdited = true
        edited.requiresConfirmation = false
        errorMessage = nil
        return edited
    }

    private func number(_ text: String) -> Double? {
        let value = Double(text.replacingOccurrences(of: ",", with: "."))
        guard let value, value.isFinite, value >= 0 else { return nil }
        return value
    }

    private static func text(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...2)).grouping(.never))
    }
}
