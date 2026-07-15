import Foundation

enum GeminiSemanticViolation: String, Error, Hashable, Sendable {
    case unsupportedSchemaVersion
    case foodCountMismatch
    case tooManyFoods
    case invalidAnalyzableState
    case invalidFailureReason
    case duplicateIndex
    case invalidIndex
    case emptyName
    case stringTooLong
    case tooManyArrayItems
    case invalidArrayString
    case invalidPortion
    case invalidConfidence
    case invalidPosition
    case invalidUnit
}

enum GeminiFailureStage: String, Equatable, Sendable {
    case requestCreation
    case transport
    case httpStatus
    case promptBlocked
    case emptyCandidates
    case candidateFinishReason
    case emptyResponseText
    case jsonDecode
    case semanticValidation
    case modelNotAnalyzable
    case nutritionResolution
    case cancelled
    case timeout
}

enum GeminiAnalysisError: Error, Equatable, Sendable {
    case missingAPIKey
    case directAPIForbidden
    case invalidConfiguration
    case imageTooLarge
    case offline
    case timeout
    case cancelled
    case badRequest
    case authentication
    case payloadTooLarge
    case rateLimited
    case server(statusCode: Int)
    case promptBlocked
    case candidateFinishReason(String)
    case emptyCandidates
    case emptyResponseText
    case decoding
    case semanticValidation(GeminiSemanticViolation)
    case transport

    var failureStage: GeminiFailureStage {
        switch self {
        case .missingAPIKey, .directAPIForbidden, .invalidConfiguration, .imageTooLarge:
            .requestCreation
        case .offline, .transport:
            .transport
        case .badRequest, .authentication, .payloadTooLarge, .rateLimited, .server:
            .httpStatus
        case .promptBlocked:
            .promptBlocked
        case .candidateFinishReason:
            .candidateFinishReason
        case .emptyCandidates:
            .emptyCandidates
        case .emptyResponseText:
            .emptyResponseText
        case .decoding:
            .jsonDecode
        case .semanticValidation:
            .semanticValidation
        case .cancelled:
            .cancelled
        case .timeout:
            .timeout
        }
    }

    var userMessage: String {
        switch self {
        case .missingAPIKey:
            "Gemini API 키가 설정되지 않았어요. Debug 설정을 확인해 주세요."
        case .directAPIForbidden:
            "이 빌드에서는 직접 Gemini 분석을 사용할 수 없어요."
        case .imageTooLarge, .payloadTooLarge:
            "사진 용량이 너무 커요. 다른 사진을 선택해 주세요."
        case .offline, .transport, .server, .badRequest, .rateLimited:
            "분석 서버에 연결하지 못했어요."
        case .timeout:
            "분석 시간이 초과됐어요. 다시 시도해 주세요."
        case .authentication:
            "Gemini 설정을 확인할 수 없어요. API 키 설정을 확인해 주세요."
        case .cancelled:
            "분석이 취소되었어요."
        case .decoding, .promptBlocked, .candidateFinishReason, .emptyCandidates, .emptyResponseText:
            "분석 결과를 처리하지 못했어요."
        case .semanticValidation:
            "일부 분석 결과를 확인해야 해요."
        default:
            "사진을 분석하지 못했어요. 다시 시도하거나 다른 사진을 선택해 주세요."
        }
    }
}

extension GeminiAnalysisError: LocalizedError {
    var errorDescription: String? { userMessage }
}
