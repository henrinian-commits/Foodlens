import Foundation

struct MFDSConfiguration: Equatable, Sendable {
    static let endpoint = URL(
        string: "https://apis.data.go.kr/1471000/FoodNtrCpntDbInfo02/getFoodNtrCpntDbInq02"
    )!

    let apiKey: String
    let baseURL: URL
    let requestTimeout: TimeInterval
    let resourceTimeout: TimeInterval
    let maximumRetries: Int
    let pageSize: Int

    init(
        apiKey: String,
        baseURL: URL = endpoint,
        requestTimeout: TimeInterval = 15,
        resourceTimeout: TimeInterval = 30,
        maximumRetries: Int = 1,
        pageSize: Int = 20
    ) throws {
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { throw MFDSAnalysisError.missingAPIKey }
        guard baseURL.scheme == "https" else { throw MFDSAnalysisError.invalidConfiguration }
        self.apiKey = key.removingPercentEncoding ?? key
        self.baseURL = baseURL
        self.requestTimeout = requestTimeout
        self.resourceTimeout = resourceTimeout
        self.maximumRetries = max(maximumRetries, 0)
        self.pageSize = min(max(pageSize, 1), 100)
    }

    static func debug(bundle: Bundle = .main) throws -> MFDSConfiguration {
        let key = bundle.object(forInfoDictionaryKey: "MFDS_API_KEY") as? String ?? ""
        return try MFDSConfiguration(apiKey: key)
    }
}

enum MFDSAnalysisError: Error, Equatable, Sendable {
    case missingAPIKey
    case invalidConfiguration
    case offline
    case timeout
    case authentication
    case rateLimited
    case client(statusCode: Int)
    case server(statusCode: Int)
    case invalidResponse
    case decoding
    case apiResult(code: String)
    case noUsableNutrition

    var userMessage: String {
        switch self {
        case .missingAPIKey, .invalidConfiguration:
            "식약처 영양정보 검색 설정을 확인해 주세요."
        case .offline, .timeout, .server:
            "영양정보 서버에 연결하지 못했어요. 다시 검색해 주세요."
        case .authentication:
            "식약처 API 인증 설정을 확인해 주세요."
        case .rateLimited:
            "영양정보 검색 요청이 많아요. 잠시 후 다시 시도해 주세요."
        case .client, .invalidResponse, .decoding, .apiResult, .noUsableNutrition:
            "영양정보 검색 결과를 처리하지 못했어요."
        }
    }

    var isRetryable: Bool {
        switch self {
        case .offline, .timeout, .server: true
        default: false
        }
    }
}
