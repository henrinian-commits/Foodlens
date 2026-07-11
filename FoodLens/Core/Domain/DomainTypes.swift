import Foundation

enum MealType: String, Codable, CaseIterable, Sendable {
    case breakfast
    case lunch
    case dinner
    case snack

    var displayName: String {
        switch self {
        case .breakfast: "아침"
        case .lunch: "점심"
        case .dinner: "저녁"
        case .snack: "간식"
        }
    }
}

enum PortionUnit: String, Codable, CaseIterable, Sendable {
    case gram
    case milliliter

    var symbol: String {
        switch self {
        case .gram: "g"
        case .milliliter: "ml"
        }
    }
}

enum CalculationBasis: String, Codable, CaseIterable, Sendable {
    case male
    case female
    case unspecified
}

extension CalculationBasis {
    var displayName: String {
        switch self {
        case .male: "남성 기준"
        case .female: "여성 기준"
        case .unspecified: "선택 안 함"
        }
    }
}

enum ActivityLevel: String, Codable, CaseIterable, Sendable {
    case sedentary
    case lightlyActive
    case moderatelyActive
    case veryActive
    case extremelyActive
}


extension ActivityLevel {
    var displayName: String {
        switch self {
        case .sedentary: "거의 활동하지 않음"
        case .lightlyActive: "가벼운 활동"
        case .moderatelyActive: "보통 활동"
        case .veryActive: "활동적"
        case .extremelyActive: "매우 활동적"
        }
    }

    var detail: String {
        switch self {
        case .sedentary: "주로 앉아서 생활"
        case .lightlyActive: "주 1~3회 가벼운 운동"
        case .moderatelyActive: "주 3~5회 보통 운동"
        case .veryActive: "주 6~7회 강도 높은 운동"
        case .extremelyActive: "매우 강한 운동 또는 육체 노동"
        }
    }
}

enum ManagementGoal: String, Codable, CaseIterable, Sendable {
    case lightTracking
    case balanced
    case weightLoss
    case maintenance
    case muscleGain
}


extension ManagementGoal {
    var displayName: String {
        switch self {
        case .lightTracking: "가볍게 기록"
        case .balanced: "건강한 균형"
        case .weightLoss: "체중 감량"
        case .maintenance: "체중 유지"
        case .muscleGain: "근육 증가"
        }
    }
}

enum GoalIntensity: String, Codable, CaseIterable, Sendable {
    case relaxed
    case moderate
    case active
}


extension GoalIntensity {
    var displayName: String {
        switch self {
        case .relaxed: "여유롭게"
        case .moderate: "보통"
        case .active: "적극적으로"
        }
    }
}

enum DietaryPreference: String, Codable, CaseIterable, Sendable {
    case none
    case vegetarian
    case vegan
}


extension DietaryPreference {
    var displayName: String {
        switch self {
        case .none: "해당 없음"
        case .vegetarian: "채식"
        case .vegan: "비건"
        }
    }
}

enum NutritionFormula: String, Codable, CaseIterable, Sendable {
    case mifflinStJeor
    case katchMcArdle
    case custom
    case unavailable
}

enum NutritionSource: String, Codable, CaseIterable, Sendable {
    case seed
    case manual
    case mfds
    case usda
}

enum NumericSanitizer {
    static func nonNegativeFinite(_ value: Double) -> Double {
        value.isFinite && value >= 0 ? value : 0
    }

    static func positiveFinite(_ value: Double, fallback: Double = 1) -> Double {
        value.isFinite && value > 0 ? value : fallback
    }

    static func optionalNonNegativeFinite(_ value: Double?) -> Double? {
        guard let value, value.isFinite, value >= 0 else { return nil }
        return value
    }

    static func optionalRange(_ value: Double?, range: ClosedRange<Double>) -> Double? {
        guard let value, value.isFinite, range.contains(value) else { return nil }
        return value
    }

    static func confidence(_ value: Double?) -> Double? {
        guard let value, value.isFinite else { return nil }
        return min(max(value, 0), 1)
    }
}

enum LocalDayKey {
    static func make(
        for date: Date,
        calendar sourceCalendar: Calendar = .autoupdatingCurrent,
        timeZone: TimeZone = .autoupdatingCurrent
    ) -> String {
        var calendar = sourceCalendar
        calendar.timeZone = timeZone
        let components = calendar.dateComponents([.year, .month, .day], from: date)
        let year = components.year ?? 0
        let month = components.month ?? 0
        let day = components.day ?? 0
        return "\(calendar.identifier):\(String(format: "%04d-%02d-%02d", year, month, day))"
    }
}
