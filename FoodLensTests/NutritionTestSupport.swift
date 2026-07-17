import Foundation
@testable import FoodLens

enum MFDSStubStep: Sendable {
    case response(Data, Int)
    case failure(URLError.Code)
}

actor MFDSTransportStub: MFDSHTTPTransport {
    private var steps: [MFDSStubStep]
    private(set) var requests: [URLRequest] = []

    init(steps: [MFDSStubStep]) { self.steps = steps }

    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        requests.append(request)
        guard !steps.isEmpty else { throw URLError(.badServerResponse) }
        switch steps.removeFirst() {
        case .response(let data, let status):
            return (data, HTTPURLResponse(
                url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil
            )!)
        case .failure(let code):
            throw URLError(code)
        }
    }

    func requestCount() -> Int { requests.count }
    func firstRequest() -> URLRequest? { requests.first }
}

actor RecordingMFDSLogger: MFDSEventLogging {
    private(set) var events: [MFDSLogEvent] = []
    func record(_ event: MFDSLogEvent) { events.append(event) }
    func snapshot() -> [MFDSLogEvent] { events }
}

actor RecordingNutritionResolutionLogger: NutritionResolutionLogging {
    private(set) var events: [NutritionResolutionLogEvent] = []
    func record(_ event: NutritionResolutionLogEvent) { events.append(event) }
    func snapshot() -> [NutritionResolutionLogEvent] { events }
}

actor NutritionRepositoryStub: NutritionRepository {
    private let result: NutritionSearchResult?
    private let error: MFDSAnalysisError?
    private(set) var queries: [NutritionSearchQuery] = []

    init(result: NutritionSearchResult? = nil, error: MFDSAnalysisError? = nil) {
        self.result = result
        self.error = error
    }

    func search(_ query: NutritionSearchQuery) async throws -> NutritionSearchResult {
        queries.append(query)
        if let error { throw error }
        return result ?? .notFound
    }

    func callCount() -> Int { queries.count }
}

actor SequencedNutritionRepositoryStub: NutritionRepository {
    private var results: [NutritionSearchResult]
    private(set) var queries: [NutritionSearchQuery] = []

    init(results: [NutritionSearchResult]) { self.results = results }

    func search(_ query: NutritionSearchQuery) async throws -> NutritionSearchResult {
        queries.append(query)
        guard !results.isEmpty else { return .notFound }
        return results.removeFirst()
    }

    func callCount() -> Int { queries.count }
}

enum NutritionTestFixture {
    static func match(
        id: String = "mfds-1",
        name: String = "비빔막국수",
        representativeName: String = "비빔막국수",
        category: String = "면 및 만두류",
        dataClass: String = "품목대표",
        maker: String = "",
        amount: Double = 100,
        unit: PortionUnit = .gram,
        kcal: Double = 150,
        score: Int = 0
    ) -> NutritionMatchCandidate {
        NutritionMatchCandidate(
            id: id,
            foodName: name,
            representativeName: representativeName,
            category: category,
            dataGroup: "음식",
            dataClass: dataClass,
            makerName: maker,
            sourceName: "식품의약품안전처",
            sourceCode: "71",
            basis: NutritionBasis(amount: amount, unit: unit),
            nutritionPerBasis: NutritionFacts(
                energyKcal: kcal,
                carbohydrateGrams: 25,
                proteinGrams: 5,
                fatGrams: 3
            ),
            servingReference: "1인분",
            foodWeight: "200g",
            dataDate: "2025-01-23",
            score: score,
            reasons: []
        )
    }

    static func query(
        name: String = "비빔막국수",
        searchTerms: [String] = [],
        amount: Double = 200,
        minimum: Double = 150,
        maximum: Double = 250,
        unit: PortionUnit = .gram,
        count: Double = 1
    ) -> NutritionSearchQuery {
        NutritionSearchQuery(
            name: name,
            searchTerms: searchTerms,
            category: "면류",
            preparation: "비빔",
            portion: PortionEstimate(
                estimatedAmount: amount,
                minimumAmount: minimum,
                maximumAmount: maximum,
                unit: unit,
                count: count
            )
        )
    }

    static func response(items: [[String: Any]], code: String = "00") throws -> Data {
        try JSONSerialization.data(withJSONObject: [
            "header": ["resultCode": code, "resultMsg": "fixture"],
            "body": ["pageNo": 1, "numOfRows": items.count, "totalCount": items.count, "items": items]
        ])
    }

    static func item(
        code: String = "D001",
        name: String = "비빔막국수",
        basis: Any = "100g",
        energy: Any = "150",
        protein: Any = "5",
        fat: Any = "3",
        carbohydrate: Any = "25"
    ) -> [String: Any] {
        [
            "FOOD_CD": code,
            "FOOD_NM_KR": name,
            "DB_GRP_NM": "음식",
            "DB_CLASS_NM": "품목대표",
            "FOOD_CAT1_NM": "면류",
            "FOOD_REF_NM": name,
            "SERVING_SIZE": basis,
            "AMT_NUM1": energy,
            "AMT_NUM3": protein,
            "AMT_NUM4": fat,
            "AMT_NUM6": carbohydrate,
            "SUB_REF_NAME": "식품의약품안전처",
            "SUB_REF_CM": "71",
            "RESEARCH_YMD": "2025-01-01"
        ]
    }
}
