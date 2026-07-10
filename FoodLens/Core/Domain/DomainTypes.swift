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

enum ActivityLevel: String, Codable, CaseIterable, Sendable {
    case sedentary
    case lightlyActive
    case moderatelyActive
    case veryActive
    case extremelyActive
}

enum ManagementGoal: String, Codable, CaseIterable, Sendable {
    case lightTracking
    case balanced
    case weightLoss
    case maintenance
    case muscleGain
}

enum GoalIntensity: String, Codable, CaseIterable, Sendable {
    case relaxed
    case moderate
    case active
}

enum DietaryPreference: String, Codable, CaseIterable, Sendable {
    case none
    case vegetarian
    case vegan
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

