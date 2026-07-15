enum GeminiAnalysisSchema {
    static let version = "1"
    static let maximumFoodCount = 8

    static let response = object([
        "schemaVersion": string(),
        "isAnalyzable": boolean(),
        "failureReason": enumeration(["", "not_food", "too_blurry", "too_dark", "occluded", "unknown"]),
        "warnings": array(string()),
        "foodCount": integer(),
        "foods": array(food)
    ], required: ["schemaVersion", "isAnalyzable", "failureReason", "warnings", "foodCount", "foods"])

    private static let food = object([
        "index": integer(),
        "nameKo": string(),
        "searchTermsKo": array(string()),
        "foodClass": string(),
        "cookingMethods": array(string()),
        "majorIngredients": array(string()),
        "portion": portion,
        "position": position,
        "confidence": number(),
        "requiresConfirmation": boolean(),
        "questions": array(string())
    ], required: [
        "index", "nameKo", "searchTermsKo", "foodClass", "cookingMethods",
        "majorIngredients", "portion", "position", "confidence", "requiresConfirmation", "questions"
    ])

    private static let portion = object([
        "estimated": number(),
        "min": number(),
        "max": number(),
        "unit": enumeration(["g", "ml"]),
        "count": number()
    ], required: ["estimated", "min", "max", "unit", "count"])

    private static let position = object([
        "x": number(),
        "y": number(),
        "width": number(),
        "height": number()
    ], required: ["x", "y", "width", "height"])

    private static func object(
        _ properties: [String: GeminiJSONValue],
        required: [String]
    ) -> GeminiJSONValue {
        .object([
            "type": .string("object"),
            "properties": .object(properties),
            "required": .array(required.map(GeminiJSONValue.string))
        ])
    }

    private static func array(_ items: GeminiJSONValue) -> GeminiJSONValue {
        .object([
            "type": .string("array"),
            "items": items
        ])
    }

    private static func string() -> GeminiJSONValue {
        .object(["type": .string("string")])
    }

    private static func enumeration(_ values: [String]) -> GeminiJSONValue {
        .object([
            "type": .string("string"),
            "enum": .array(values.map(GeminiJSONValue.string))
        ])
    }

    private static func boolean() -> GeminiJSONValue {
        .object(["type": .string("boolean")])
    }

    private static func integer() -> GeminiJSONValue {
        .object(["type": .string("integer")])
    }

    private static func number() -> GeminiJSONValue {
        .object(["type": .string("number")])
    }
}
