import Foundation

struct GeminiResponseDTO: Decodable, Sendable {
    struct Candidate: Decodable, Sendable {
        struct Content: Decodable, Sendable {
            struct Part: Decodable, Sendable {
                let text: String?
            }

            let parts: [Part]

            private enum CodingKeys: String, CodingKey { case parts }

            init(from decoder: Decoder) throws {
                let container = try decoder.container(keyedBy: CodingKeys.self)
                parts = (try? container.decode([Part].self, forKey: .parts)) ?? []
            }
        }

        let content: Content?
        let finishReason: String?
    }

    struct PromptFeedback: Decodable, Sendable {
        let blockReason: String?
    }

    let candidates: [Candidate]?
    let promptFeedback: PromptFeedback?
}

struct GeminiAnalysisResponseDTO: Decodable, Equatable, Sendable {
    struct Food: Decodable, Equatable, Sendable {
        struct Portion: Decodable, Equatable, Sendable {
            let estimated: Double?
            let min: Double?
            let max: Double?
            let unit: String
            let count: Double?

            private enum CodingKeys: String, CodingKey { case estimated, min, max, unit, count }

            init() {
                self.init(estimated: nil, min: nil, max: nil, unit: "", count: nil)
            }

            private init(estimated: Double?, min: Double?, max: Double?, unit: String, count: Double?) {
                self.estimated = estimated
                self.min = min
                self.max = max
                self.unit = unit
                self.count = count
            }

            init(from decoder: Decoder) throws {
                guard let container = try? decoder.container(keyedBy: CodingKeys.self) else {
                    self.init()
                    return
                }
                self.init(
                    estimated: try? container.decode(Double.self, forKey: .estimated),
                    min: try? container.decode(Double.self, forKey: .min),
                    max: try? container.decode(Double.self, forKey: .max),
                    unit: (try? container.decode(String.self, forKey: .unit)) ?? "",
                    count: try? container.decode(Double.self, forKey: .count)
                )
            }
        }

        struct Position: Decodable, Equatable, Sendable {
            let x: Double?
            let y: Double?
            let width: Double?
            let height: Double?

            private enum CodingKeys: String, CodingKey { case x, y, width, height }

            init(from decoder: Decoder) throws {
                guard let container = try? decoder.container(keyedBy: CodingKeys.self) else {
                    x = nil
                    y = nil
                    width = nil
                    height = nil
                    return
                }
                x = try? container.decode(Double.self, forKey: .x)
                y = try? container.decode(Double.self, forKey: .y)
                width = try? container.decode(Double.self, forKey: .width)
                height = try? container.decode(Double.self, forKey: .height)
            }
        }

        let index: Int?
        let nameKo: String
        let searchTermsKo: [String]
        let foodClass: String
        let cookingMethods: [String]
        let majorIngredients: [String]
        let portion: Portion
        let position: Position?
        let confidence: Double?
        let requiresConfirmation: Bool
        let questions: [String]

        private enum CodingKeys: String, CodingKey {
            case index, nameKo, searchTermsKo, foodClass, cookingMethods, majorIngredients
            case portion, position, confidence, requiresConfirmation, questions
        }

        init(from decoder: Decoder) throws {
            guard let container = try? decoder.container(keyedBy: CodingKeys.self) else {
                index = nil
                nameKo = ""
                searchTermsKo = []
                foodClass = ""
                cookingMethods = []
                majorIngredients = []
                portion = Portion()
                position = nil
                confidence = nil
                requiresConfirmation = true
                questions = []
                return
            }
            index = try? container.decode(Int.self, forKey: .index)
            nameKo = (try? container.decode(String.self, forKey: .nameKo)) ?? ""
            searchTermsKo = (try? container.decode([String].self, forKey: .searchTermsKo)) ?? []
            foodClass = (try? container.decode(String.self, forKey: .foodClass)) ?? ""
            cookingMethods = (try? container.decode([String].self, forKey: .cookingMethods)) ?? []
            majorIngredients = (try? container.decode([String].self, forKey: .majorIngredients)) ?? []
            portion = (try? container.decode(Portion.self, forKey: .portion)) ?? Portion()
            position = try? container.decode(Position.self, forKey: .position)
            confidence = try? container.decode(Double.self, forKey: .confidence)
            requiresConfirmation = (try? container.decode(Bool.self, forKey: .requiresConfirmation)) ?? false
            questions = (try? container.decode([String].self, forKey: .questions)) ?? []
        }
    }

    let schemaVersion: String
    let isAnalyzable: Bool
    let failureReason: String
    let warnings: [String]
    let foodCount: Int
    let foods: [Food]

    private enum CodingKeys: String, CodingKey {
        case schemaVersion, isAnalyzable, failureReason, warnings, foodCount, foods
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = (try? container.decode(String.self, forKey: .schemaVersion)) ?? ""
        isAnalyzable = (try? container.decode(Bool.self, forKey: .isAnalyzable)) ?? true
        failureReason = (try? container.decode(String.self, forKey: .failureReason)) ?? "unknown"
        warnings = (try? container.decode([String].self, forKey: .warnings)) ?? []
        foods = (try? container.decode([Food].self, forKey: .foods)) ?? []
        foodCount = (try? container.decode(Int.self, forKey: .foodCount)) ?? foods.count
    }
}
