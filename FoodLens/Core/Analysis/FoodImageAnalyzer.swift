import Foundation

protocol FoodImageAnalyzer {
    func analyze(_ image: PreparedImage) async throws -> FoodAnalysisResult
}

struct FoodImageAnalyzerSet {
    let fast: any FoodImageAnalyzer
    let accurate: any FoodImageAnalyzer

    static var mock: FoodImageAnalyzerSet {
        FoodImageAnalyzerSet(fast: MockFoodImageAnalyzer(), accurate: MockFoodImageAnalyzer())
    }
}

enum FoodAnalysisError: LocalizedError {
    case unavailable
    case mockFailure

    var errorDescription: String? { "사진을 분석하지 못했어요. 다른 사진으로 다시 시도해 주세요." }
}

enum MockAnalysisScenario: Sendable {
    case multipleFoods, singleFood, partialSuccess, unable, error, slow
}

struct MockFoodImageAnalyzer: FoodImageAnalyzer {
    let scenario: MockAnalysisScenario
    var delayNanoseconds: UInt64
    var onReceive: (@Sendable (PreparedImage) -> Void)?

    init(scenario: MockAnalysisScenario = .multipleFoods, delayNanoseconds: UInt64 = 350_000_000,
         onReceive: (@Sendable (PreparedImage) -> Void)? = nil) {
        self.scenario = scenario
        self.delayNanoseconds = delayNanoseconds
        self.onReceive = onReceive
    }

    func analyze(_ image: PreparedImage) async throws -> FoodAnalysisResult {
        onReceive?(image)
        try await Task.sleep(nanoseconds: scenario == .slow ? 10_000_000_000 : delayNanoseconds)
        try Task.checkCancellation()
        switch scenario {
        case .multipleFoods, .slow: return .init(candidates: Self.standardCandidates)
        case .singleFood: return .init(candidates: [Self.standardCandidates[0]])
        case .partialSuccess:
            var candidates = Self.standardCandidates
            candidates[2].requiresConfirmation = true
            return .init(candidates: candidates, warnings: [.init(candidateID: candidates[2].id, message: "김치의 양을 확인해 주세요.")])
        case .unable:
            return .init(
                isAnalyzable: false,
                failureReason: .unknown,
                candidates: []
            )
        case .error: throw FoodAnalysisError.mockFailure
        }
    }

    static let standardCandidates: [FoodCandidate] = [
        candidate("흰밥", amount: 210, range: 180...240, kcal: 310, carbs: 68, protein: 6, fat: 1, confidence: 0.91),
        candidate("계란말이", amount: 100, range: 80...120, kcal: 170, carbs: 3, protein: 12, fat: 12, confidence: 0.78),
        candidate("김치", amount: 45, range: 30...60, kcal: 18, carbs: 3, protein: 1, fat: 0.3, confidence: 0.64)
    ]

    private static func candidate(_ name: String, amount: Double, range: ClosedRange<Double>, kcal: Double,
                                  carbs: Double, protein: Double, fat: Double, confidence: Double) -> FoodCandidate {
        FoodCandidate(name: name, category: "한식", portion: .init(estimatedAmount: amount,
            minimumAmount: range.lowerBound, maximumAmount: range.upperBound, unit: .gram,
            count: 1, servingDescription: "추정 1인분"), nutrition: .init(energyKcal: kcal,
            carbohydrateGrams: carbs, proteinGrams: protein, fatGrams: fat),
            nutritionSource: .seed, confidence: confidence)
    }
}
