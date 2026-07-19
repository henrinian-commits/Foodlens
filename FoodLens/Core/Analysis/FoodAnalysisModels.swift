import Foundation

enum FoodAnalysisFailureReason: String, Equatable, Sendable {
    case notFood = "not_food"
    case tooBlurry = "too_blurry"
    case tooDark = "too_dark"
    case occluded
    case unknown

    init(modelValue: String) {
        self = Self(rawValue: modelValue.trimmingCharacters(in: .whitespacesAndNewlines)) ?? .unknown
    }

    var userMessage: String {
        switch self {
        case .notFood:
            "사진에서 음식을 찾지 못했어요."
        case .tooBlurry:
            "사진이 흐려요. 카메라를 고정하고 음식에 초점을 맞춰 다시 촬영해 주세요."
        case .tooDark:
            "사진이 너무 어두워요. 밝은 곳에서 다시 촬영해 주세요."
        case .occluded:
            "음식이 가려져 있어요. 음식 전체가 보이도록 다시 촬영해 주세요."
        case .unknown:
            "사진에서 음식을 확인하기 어려워요. 더 선명한 사진으로 다시 시도해 주세요."
        }
    }
}

struct AnalysisWarning: Identifiable, Equatable, Sendable {
    let id: UUID
    let candidateID: UUID?
    let message: String

    init(id: UUID = UUID(), candidateID: UUID? = nil, message: String) {
        self.id = id
        self.candidateID = candidateID
        self.message = message
    }
}

struct FoodAnalysisResult: Equatable, Sendable {
    let id: UUID
    let isAnalyzable: Bool
    let failureReason: FoodAnalysisFailureReason?
    var candidates: [FoodCandidate]
    var warnings: [AnalysisWarning]

    init(
        id: UUID = UUID(),
        isAnalyzable: Bool = true,
        failureReason: FoodAnalysisFailureReason? = nil,
        candidates: [FoodCandidate],
        warnings: [AnalysisWarning] = []
    ) {
        self.id = id
        self.isAnalyzable = isAnalyzable
        self.failureReason = failureReason
        self.candidates = candidates
        self.warnings = warnings
    }

    var isPartial: Bool {
        isAnalyzable && (!warnings.isEmpty || candidates.contains {
            $0.needsFoodReview || $0.needsPortionReview || $0.needsNutritionReview
        })
    }
}

struct FoodPosition: Equatable, Sendable {
    let x: Double
    let y: Double
    let width: Double
    let height: Double
}

enum FoodReviewState: String, Equatable, Sendable {
    case accepted
    case needsReview
    case invalid
}

enum PortionReviewState: String, Equatable, Sendable {
    case accepted
    case needsReview
    case invalid
}

struct FoodCandidate: Identifiable, Equatable, Sendable {
    let id: UUID
    let originalName: String
    var name: String
    var searchName: String
    var searchTerms: [String]
    var category: String
    var preparation: String
    var majorIngredients: [String]
    var portion: PortionEstimate
    var nutrition: NutritionFacts
    var nutritionSource: NutritionSource
    var nutritionState: NutritionResolutionState
    var nutritionMatches: [NutritionMatchCandidate]
    var nutritionMetadata: NutritionSourceMetadata?
    var nutritionErrorMessage: String?
    var position: FoodPosition?
    var confidence: Double
    var isUserEdited: Bool
    var foodReviewState: FoodReviewState
    var portionReviewState: PortionReviewState

    var needsFoodReview: Bool {
        get { foodReviewState != .accepted }
        set { foodReviewState = newValue ? .needsReview : .accepted }
    }

    var needsPortionReview: Bool {
        get { portionReviewState != .accepted }
        set { portionReviewState = newValue ? .needsReview : .accepted }
    }

    var needsNutritionReview: Bool {
        !nutritionState.isResolved
    }

    var selectedNutritionCandidateID: String? {
        nutritionMetadata?.referenceID
    }

    var requiresConfirmation: Bool {
        get { needsFoodReview || needsPortionReview }
        set {
            needsFoodReview = newValue
            if !newValue { needsPortionReview = false }
        }
    }

    init(
        id: UUID = UUID(), name: String, originalName: String? = nil,
        searchName: String = "", searchTerms: [String] = [], category: String = "",
        preparation: String = "", majorIngredients: [String] = [], portion: PortionEstimate,
        nutrition: NutritionFacts, nutritionSource: NutritionSource = .manual,
        nutritionState: NutritionResolutionState? = nil,
        nutritionMatches: [NutritionMatchCandidate] = [],
        nutritionMetadata: NutritionSourceMetadata? = nil,
        nutritionErrorMessage: String? = nil,
        position: FoodPosition? = nil, confidence: Double = 0.5,
        isUserEdited: Bool = false,
        needsFoodReview: Bool? = nil,
        needsPortionReview: Bool = false,
        requiresConfirmation: Bool = false
    ) {
        self.id = id
        self.originalName = originalName ?? name
        self.name = name
        self.searchName = searchName.isEmpty ? name : searchName
        self.searchTerms = searchTerms.isEmpty ? [self.searchName] : searchTerms
        self.category = category
        self.preparation = preparation
        self.majorIngredients = majorIngredients
        self.portion = portion
        self.nutrition = nutrition
        self.nutritionSource = nutritionSource
        if let nutritionState {
            self.nutritionState = nutritionState
        } else if nutritionSource == .seed || nutritionSource == .mfds {
            self.nutritionState = .automaticMatch
        } else if nutrition != .zero {
            self.nutritionState = .manual
        } else {
            self.nutritionState = .idle
        }
        self.nutritionMatches = nutritionMatches
        self.nutritionMetadata = nutritionMetadata
        self.nutritionErrorMessage = nutritionErrorMessage
        self.position = position
        self.confidence = min(max(confidence.isFinite ? confidence : 0, 0), 1)
        self.isUserEdited = isUserEdited
        foodReviewState = (needsFoodReview ?? requiresConfirmation) ? .needsReview : .accepted
        portionReviewState = needsPortionReview ? .needsReview : .accepted
    }

    var validationMessage: String? {
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return "음식 이름을 입력해 주세요." }
        let values = [portion.estimatedAmount, portion.minimumAmount, portion.maximumAmount,
                      portion.count, nutrition.energyKcal, nutrition.carbohydrateGrams,
                      nutrition.proteinGrams, nutrition.fatGrams]
        guard values.allSatisfy({ $0.isFinite && $0 >= 0 }), portion.count > 0 else { return "0 이상의 유효한 숫자를 입력해 주세요." }
        guard portion.minimumAmount <= portion.estimatedAmount,
              portion.estimatedAmount <= portion.maximumAmount else { return "최소값, 예상값, 최대값 순서를 확인해 주세요." }
        guard !needsFoodReview else { return "음식 이름을 확인해 주세요." }
        guard !needsPortionReview else { return "예상 중량을 확인해 주세요." }
        guard !needsNutritionReview else { return nutritionStatusMessage }
        return nil
    }

    var nutritionStatusMessage: String {
        switch nutritionState {
        case .idle: "영양정보를 검색해 주세요."
        case .searching: "영양정보를 검색하고 있어요."
        case .automaticMatch: "영양정보가 자동으로 연결됐어요."
        case .selectedMatch: "선택한 영양정보가 연결됐어요."
        case .needsSelection: "영양정보를 선택해 주세요."
        case .notFound: "영양정보를 찾지 못했어요."
        case .unitMismatch: "중량 단위를 확인해 주세요."
        case .configurationError: nutritionErrorMessage ?? "식약처 검색 설정을 확인해 주세요."
        case .networkError: nutritionErrorMessage ?? "영양정보 서버에 연결하지 못했어요."
        case .timeout: nutritionErrorMessage ?? "영양정보 검색 시간이 초과됐어요."
        case .resourceUnavailable: nutritionErrorMessage ?? "잠시 후 다시 검색해 주세요."
        case .cancelled: nutritionErrorMessage ?? "영양정보 검색을 취소했어요."
        case .manual: "직접 입력한 영양정보예요."
        }
    }

    var confidenceLabel: String {
        confidence >= 0.75 ? "높음" : confidence >= 0.45 ? "보통" : "낮음"
    }
}
