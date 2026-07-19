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
        basisAmount: Double = 100,
        kcal: Double = 200,
        carbohydrate: Double = 20,
        protein: Double = 10,
        fat: Double = 5,
        sourceName: String = "Stub MFDS",
        dataVersion: String = "test-v1",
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
            sourceName: sourceName,
            sourceCode: "stub",
            basis: NutritionBasis(amount: basisAmount, unit: unit),
            nutritionPerBasis: NutritionFacts(
                energyKcal: kcal,
                carbohydrateGrams: carbohydrate,
                proteinGrams: protein,
                fatGrams: fat
            ),
            servingReference: "",
            foodWeight: "",
            dataDate: dataVersion,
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

    @discardableResult
    static func waitUntil(
        iterations: Int = 2_000,
        _ condition: @escaping () async -> Bool
    ) async -> Bool {
        for _ in 0..<iterations {
            if await condition() { return true }
            await Task.yield()
        }
        return false
    }
}
