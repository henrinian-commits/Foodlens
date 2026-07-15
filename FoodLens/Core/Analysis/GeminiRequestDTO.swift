import Foundation

indirect enum GeminiJSONValue: Encodable, Equatable, Sendable {
    case string(String)
    case number(Double)
    case integer(Int)
    case boolean(Bool)
    case object([String: GeminiJSONValue])
    case array([GeminiJSONValue])

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .string(let value): try container.encode(value)
        case .number(let value): try container.encode(value)
        case .integer(let value): try container.encode(value)
        case .boolean(let value): try container.encode(value)
        case .object(let value): try container.encode(value)
        case .array(let value): try container.encode(value)
        }
    }
}

struct GeminiRequestDTO: Encodable, Sendable {
    struct Content: Encodable, Sendable {
        let role: String
        let parts: [Part]
    }

    struct Part: Encodable, Sendable {
        struct InlineData: Encodable, Sendable {
            let mimeType: String
            let data: String
        }

        let text: String?
        let inlineData: InlineData?

        static func text(_ value: String) -> Self {
            Self(text: value, inlineData: nil)
        }

        static func image(mimeType: String, data: String) -> Self {
            Self(text: nil, inlineData: .init(mimeType: mimeType, data: data))
        }
    }

    struct GenerationConfig: Encodable, Sendable {
        struct ThinkingConfig: Encodable, Sendable {
            let thinkingLevel: String
        }

        let thinkingConfig: ThinkingConfig
        let mediaResolution: String
        let responseMimeType: String
        let responseJsonSchema: GeminiJSONValue
        let maxOutputTokens: Int
    }

    let contents: [Content]
    let generationConfig: GenerationConfig

    init(image: PreparedImage, configuration: GeminiConfiguration) {
        contents = [Content(role: "user", parts: [
            .text(GeminiAnalysisPrompt.text),
            .image(mimeType: "image/jpeg", data: image.jpegData.base64EncodedString())
        ])]
        generationConfig = GenerationConfig(
            thinkingConfig: .init(thinkingLevel: configuration.profile.thinkingLevel),
            mediaResolution: configuration.mediaResolution.rawValue,
            responseMimeType: "application/json",
            responseJsonSchema: GeminiAnalysisSchema.response,
            maxOutputTokens: configuration.maxOutputTokens
        )
    }
}
