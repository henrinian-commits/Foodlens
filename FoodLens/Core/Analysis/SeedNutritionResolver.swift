import Foundation

struct ResolvedNutrition: Equatable, Sendable {
    let nutrition: NutritionFacts
    let source: NutritionSource
}

protocol NutritionResolving: Sendable {
    func resolve(
        name: String,
        searchTerms: [String],
        portion: PortionEstimate
    ) -> ResolvedNutrition?
}

struct SeedNutritionResolver: NutritionResolving {
    private struct Seed: Sendable {
        let names: Set<String>
        let unit: PortionUnit
        let nutritionPer100: NutritionFacts
    }

    private static let seeds: [Seed] = [
        seed(["흰밥", "쌀밥", "밥"], kcal: 148, carbs: 32.7, protein: 2.7, fat: 0.3),
        seed(["현미밥"], kcal: 145, carbs: 30.3, protein: 3.0, fat: 1.1),
        seed(["계란말이", "달걀말이"], kcal: 170, carbs: 3, protein: 12, fat: 12),
        seed(["김치", "배추김치"], kcal: 40, carbs: 6.7, protein: 2.2, fat: 0.7),
        seed(["비빔밥"], kcal: 140, carbs: 22, protein: 5, fat: 4),
        seed(["불고기", "소불고기"], kcal: 180, carbs: 8, protein: 18, fat: 9),
        seed(["닭가슴살"], kcal: 165, carbs: 0, protein: 31, fat: 3.6),
        seed(["김치찌개"], kcal: 58, carbs: 4, protein: 5, fat: 3),
        seed(["된장찌개"], kcal: 45, carbs: 5, protein: 4, fat: 2),
        seed(["라면"], kcal: 138, carbs: 20, protein: 3, fat: 5),
        seed(["아메리카노", "블랙커피"], unit: .milliliter, kcal: 1, carbs: 0, protein: 0.1, fat: 0)
    ]

    func resolve(
        name: String,
        searchTerms: [String],
        portion: PortionEstimate
    ) -> ResolvedNutrition? {
        let terms = Set(([name] + searchTerms).map(Self.normalize).filter { !$0.isEmpty })
        guard let seed = Self.seeds.first(where: {
            $0.unit == portion.unit && !$0.names.isDisjoint(with: terms)
        }) else {
            return nil
        }
        return ResolvedNutrition(
            nutrition: seed.nutritionPer100.scaled(by: portion.estimatedAmount / 100),
            source: .seed
        )
    }

    private static func seed(
        _ names: [String],
        unit: PortionUnit = .gram,
        kcal: Double,
        carbs: Double,
        protein: Double,
        fat: Double
    ) -> Seed {
        Seed(
            names: Set(names.map(normalize)),
            unit: unit,
            nutritionPer100: NutritionFacts(
                energyKcal: kcal,
                carbohydrateGrams: carbs,
                proteinGrams: protein,
                fatGrams: fat
            )
        )
    }

    private static func normalize(_ value: String) -> String {
        value.lowercased().filter { !$0.isWhitespace && $0 != "-" && $0 != "_" }
    }
}
