import Foundation

enum NutritionScalingError: Error, Equatable, Sendable {
    case invalidBasis
    case invalidPortion
    case unitMismatch
}

struct NutritionRoundingPolicy: Sendable {
    func facts(_ facts: NutritionFacts) -> NutritionFacts {
        NutritionFacts(
            energyKcal: round(facts.energyKcal, places: 0),
            carbohydrateGrams: round(facts.carbohydrateGrams, places: 1),
            proteinGrams: round(facts.proteinGrams, places: 1),
            fatGrams: round(facts.fatGrams, places: 1)
        )
    }

    private func round(_ value: Double, places: Int) -> Double {
        let multiplier = pow(10.0, Double(places))
        return (value * multiplier).rounded() / multiplier
    }
}

struct NutritionCalculator: Sendable {
    let rounding: NutritionRoundingPolicy

    init(rounding: NutritionRoundingPolicy = NutritionRoundingPolicy()) {
        self.rounding = rounding
    }

    func calculate(
        candidate: NutritionMatchCandidate,
        portion: PortionEstimate
    ) throws -> CalculatedNutrition {
        guard candidate.basis.amount.isFinite, candidate.basis.amount > 0 else {
            throw NutritionScalingError.invalidBasis
        }
        guard portion.estimatedAmount.isFinite, portion.estimatedAmount > 0,
              portion.minimumAmount.isFinite, portion.minimumAmount > 0,
              portion.maximumAmount.isFinite, portion.maximumAmount > 0 else {
            throw NutritionScalingError.invalidPortion
        }
        guard candidate.basis.unit == portion.unit else {
            throw NutritionScalingError.unitMismatch
        }

        return CalculatedNutrition(
            estimated: scaled(candidate, amount: portion.estimatedAmount),
            minimum: scaled(candidate, amount: portion.minimumAmount),
            maximum: scaled(candidate, amount: portion.maximumAmount)
        )
    }

    private func scaled(_ candidate: NutritionMatchCandidate, amount: Double) -> NutritionFacts {
        rounding.facts(candidate.nutritionPerBasis.scaled(by: amount / candidate.basis.amount))
    }
}
