import Foundation
@testable import FoodLens

enum GeminiTransportStep: Sendable {
    case response(Data, Int)
    case failure(URLError.Code)
}

actor GeminiTransportStub: GeminiHTTPTransport {
    private var steps: [GeminiTransportStep]
    private(set) var requests: [URLRequest] = []

    init(steps: [GeminiTransportStep]) {
        self.steps = steps
    }

    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        requests.append(request)
        guard !steps.isEmpty else { throw URLError(.badServerResponse) }
        let step = steps.removeFirst()
        switch step {
        case .response(let data, let statusCode):
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: statusCode,
                httpVersion: nil,
                headerFields: nil
            )!
            return (data, response)
        case .failure(let code):
            throw URLError(code)
        }
    }

    func requestCount() -> Int { requests.count }
    func firstRequest() -> URLRequest? { requests.first }
}

actor RecordingGeminiLogger: GeminiEventLogging {
    private(set) var events: [GeminiLogEvent] = []
    func record(_ event: GeminiLogEvent) { events.append(event) }
    func snapshot() -> [GeminiLogEvent] { events }
}

actor RecordingGeminiSleeper: GeminiSleeping {
    private(set) var delays: [UInt64] = []
    func sleep(nanoseconds: UInt64) { delays.append(nanoseconds) }
    func callCount() -> Int { delays.count }
}

enum GeminiTestFixture {
    static let dummyAPIKey = "fixture-api-key-not-secret"

    static func configuration(
        profile: GeminiModelProfile = .fast,
        mediaResolutionOverride: GeminiMediaResolution? = nil,
        maximumRetries: Int = 0,
        initialBackoffNanoseconds: UInt64 = 0
    ) throws -> GeminiConfiguration {
        try GeminiConfiguration(
            apiKey: dummyAPIKey,
            profile: profile,
            baseURL: URL(string: "https://example.test")!,
            mediaResolutionOverride: mediaResolutionOverride,
            maximumRetries: maximumRetries,
            initialBackoffNanoseconds: initialBackoffNanoseconds
        )
    }

    static func preparedImage(data: Data = Data([0xFF, 0xD8, 0xFF, 0xD9])) -> PreparedImage {
        PreparedImage(
            jpegData: data,
            pixelWidth: 10,
            pixelHeight: 10,
            byteCount: data.count,
            mimeType: "image/jpeg",
            preprocessingVersion: "test",
            originalPixelWidth: 10,
            originalPixelHeight: 10
        )
    }

    static func food(
        index: Int = 0,
        name: String = "흰밥",
        searchTerms: [String] = ["쌀밥"],
        estimated: Double = 200,
        minimum: Double = 180,
        maximum: Double = 220,
        unit: String = "g",
        confidence: Double = 0.9,
        position: [String: Any] = ["x": 0.1, "y": 0.1, "width": 0.4, "height": 0.4],
        requiresConfirmation: Bool = false,
        questions: [String] = []
    ) -> [String: Any] {
        [
            "index": index,
            "nameKo": name,
            "searchTermsKo": searchTerms,
            "foodClass": "한식",
            "cookingMethods": ["조리"],
            "majorIngredients": ["쌀"],
            "portion": [
                "estimated": estimated,
                "min": minimum,
                "max": maximum,
                "unit": unit,
                "count": 1
            ],
            "position": position,
            "confidence": confidence,
            "requiresConfirmation": requiresConfirmation,
            "questions": questions
        ]
    }

    static func payload(
        foods: [[String: Any]] = [food()],
        isAnalyzable: Bool = true,
        failureReason: String = "",
        warnings: [String] = [],
        foodCount: Int? = nil,
        schemaVersion: String = "1"
    ) -> [String: Any] {
        [
            "schemaVersion": schemaVersion,
            "isAnalyzable": isAnalyzable,
            "failureReason": failureReason,
            "warnings": warnings,
            "foodCount": foodCount ?? foods.count,
            "foods": foods
        ]
    }

    static func envelope(payload: [String: Any] = payload()) throws -> Data {
        let payloadData = try JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys])
        let payloadText = String(decoding: payloadData, as: UTF8.self)
        return try JSONSerialization.data(withJSONObject: [
            "candidates": [[
                "content": ["parts": [["text": payloadText]]],
                "finishReason": "STOP"
            ]]
        ])
    }

    static func decodePayload(_ dictionary: [String: Any]) throws -> GeminiAnalysisResponseDTO {
        let data = try JSONSerialization.data(withJSONObject: dictionary)
        return try JSONDecoder().decode(GeminiAnalysisResponseDTO.self, from: data)
    }
}
