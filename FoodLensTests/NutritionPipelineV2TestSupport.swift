import XCTest
@testable import FoodLens

enum NutritionPipelineV2TestSupport {
    static func candidate(
        _ name: String,
        id: UUID = UUID(),
        amount: Double = 100,
        unit: PortionUnit = .gram,
        category: String = "",
        preparation: String = "",
        confidence: Double = 0.9,
        needsFoodReview: Bool = false,
        needsPortionReview: Bool = false
    ) -> FoodCandidate {
        FoodCandidate(
            id: id,
            name: name,
            category: category,
            preparation: preparation,
            portion: PortionEstimate(
                estimatedAmount: amount,
                minimumAmount: amount,
                maximumAmount: amount,
                unit: unit
            ),
            nutrition: .zero,
            nutritionState: .idle,
            confidence: confidence,
            needsFoodReview: needsFoodReview,
            needsPortionReview: needsPortionReview
        )
    }

    static func match(
        _ name: String,
        id: String = UUID().uuidString,
        unit: PortionUnit = .gram,
        kcal: Double = 200,
        commercial: Bool = false
    ) -> NutritionMatchCandidate {
        NutritionMatchCandidate(
            id: id,
            foodName: name,
            representativeName: name,
            category: "테스트",
            dataGroup: "테스트",
            dataClass: commercial ? "상용제품" : "품목대표",
            makerName: commercial ? "테스트 브랜드" : "",
            sourceName: "Stub MFDS",
            sourceCode: "stub",
            basis: NutritionBasis(amount: 100, unit: unit),
            nutritionPerBasis: NutritionFacts(
                energyKcal: kcal,
                carbohydrateGrams: 20,
                proteinGrams: 10,
                fatGrams: 5
            ),
            servingReference: "",
            foodWeight: "",
            dataDate: "",
            score: 100,
            reasons: [.exactName, .validBasis]
        )
    }

    static func pipeline(
        provider: StubNutritionProvider,
        clock: any NutritionPipelineClock = StubNutritionPipelineClock()
    ) throws -> NutritionPipelineV2 {
        NutritionPipelineV2(
            catalog: try LocalNutritionCatalog.bundled(),
            remoteProvider: provider,
            clock: clock
        )
    }

    static func waitUntil(
        iterations: Int = 2_000,
        _ condition: @escaping () async -> Bool
    ) async {
        for _ in 0..<iterations {
            if await condition() { return }
            await Task.yield()
        }
    }
}
