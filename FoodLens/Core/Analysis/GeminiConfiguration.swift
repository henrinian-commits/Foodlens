import Foundation

enum GeminiMediaResolution: String, Equatable, Sendable {
    case low = "MEDIA_RESOLUTION_LOW"
    case medium = "MEDIA_RESOLUTION_MEDIUM"
}

enum GeminiModelProfile: String, CaseIterable, Equatable, Sendable {
    case fast
    case accurate

    var modelName: String {
        switch self {
        case .fast: "gemini-3.1-flash-lite"
        case .accurate: "gemini-3.5-flash"
        }
    }

    var thinkingLevel: String {
        switch self {
        case .fast: "minimal"
        case .accurate: "low"
        }
    }

    var requestTimeout: TimeInterval {
        switch self {
        case .fast: 45
        case .accurate: 75
        }
    }

    var resourceTimeout: TimeInterval {
        switch self {
        case .fast: 60
        case .accurate: 90
        }
    }

    var maxOutputTokens: Int {
        switch self {
        case .fast: 1_536
        case .accurate: 2_048
        }
    }

    var mediaResolution: GeminiMediaResolution { .medium }
    var maximumImageLongEdge: Int { 1_024 }
    var targetImageByteRange: ClosedRange<Int> { 600_000...800_000 }
    var maximumImageByteCount: Int { 1_000_000 }
}

struct GeminiConfiguration: Sendable {
    static let defaultProfile = GeminiModelProfile.fast
    static let apiKeyInfoKey = "GEMINI_API_KEY"

    let apiKey: String
    let profile: GeminiModelProfile
    let baseURL: URL
    let mediaResolution: GeminiMediaResolution
    let maximumRetries: Int
    let initialBackoffNanoseconds: UInt64

    var modelName: String { profile.modelName }
    var requestTimeout: TimeInterval { profile.requestTimeout }
    var resourceTimeout: TimeInterval { profile.resourceTimeout }
    var maxOutputTokens: Int { profile.maxOutputTokens }

    init(
        apiKey: String,
        profile: GeminiModelProfile = Self.defaultProfile,
        baseURL: URL = URL(string: "https://generativelanguage.googleapis.com")!,
        mediaResolutionOverride: GeminiMediaResolution? = nil,
        maximumRetries: Int = 0,
        initialBackoffNanoseconds: UInt64 = 500_000_000
    ) throws {
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { throw GeminiAnalysisError.missingAPIKey }
        guard (0...5).contains(maximumRetries) else {
            throw GeminiAnalysisError.invalidConfiguration
        }
        self.apiKey = key
        self.profile = profile
        self.baseURL = baseURL
        mediaResolution = mediaResolutionOverride ?? profile.mediaResolution
        self.maximumRetries = maximumRetries
        self.initialBackoffNanoseconds = initialBackoffNanoseconds
    }

    static func debug(
        profile: GeminiModelProfile = defaultProfile,
        infoDictionary: [String: Any] = Bundle.main.infoDictionary ?? [:]
    ) throws -> Self {
        let key = infoDictionary[apiKeyInfoKey] as? String ?? ""
        return try Self(apiKey: key, profile: profile)
    }
}
