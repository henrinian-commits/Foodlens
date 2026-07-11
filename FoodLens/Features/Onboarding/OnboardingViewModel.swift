import Foundation
import Observation

@MainActor
@Observable
final class OnboardingViewModel {
    enum Step: Int, CaseIterable {
        case welcome
        case basics
        case goals
        case optionalDetails
        case summary

        var title: String {
            switch self {
            case .welcome: "FoodLens 시작하기"
            case .basics: "기본 정보"
            case .goals: "활동과 목표"
            case .optionalDetails: "선택 정보"
            case .summary: "나의 하루 목표"
            }
        }
    }

    private let repository: SwiftDataRepository?
    private let referenceDate: Date
    private let calendar: Calendar

    var step: Step = .welcome
    var calculationBasis: CalculationBasis?
    var birthYearText = ""
    var heightText = ""
    var weightText = ""
    var activityLevel: ActivityLevel = .moderatelyActive
    var managementGoal: ManagementGoal = .balanced
    var goalIntensity: GoalIntensity = .moderate
    var bodyFatText = ""
    var skeletalMuscleMassText = ""
    var targetWeightText = ""
    var weeklyExerciseCountText = ""
    var weeklyExerciseMinutesText = ""
    var allergiesText = ""
    var dietaryPreference: DietaryPreference = .none
    var avoidedFoodsText = ""
    private(set) var issues: [ProfileValidationIssue] = []
    private(set) var calculation: NutritionGoalCalculation?
    private(set) var saveErrorMessage: String?

    init(
        repository: SwiftDataRepository?,
        referenceDate: Date = .now,
        calendar: Calendar = .autoupdatingCurrent
    ) {
        self.repository = repository
        self.referenceDate = referenceDate
        self.calendar = calendar
    }

    var progress: Double {
        Double(step.rawValue + 1) / Double(Step.allCases.count)
    }

    var canMoveBack: Bool { step != .welcome }

    var primaryButtonTitle: String {
        switch step {
        case .welcome: "계속"
        case .summary: "오늘 화면으로"
        default: "다음"
        }
    }

    func message(for field: ProfileField) -> String? {
        issues.first(where: { $0.field == field })?.message
    }

    func moveBack() {
        guard let previous = Step(rawValue: step.rawValue - 1) else { return }
        issues = []
        saveErrorMessage = nil
        step = previous
    }

    @discardableResult
    func performPrimaryAction() -> Bool {
        saveErrorMessage = nil
        switch step {
        case .welcome:
            step = .basics
            return true
        case .basics:
            guard validate(fields: [.calculationBasis, .birthYear, .height, .weight]) else { return false }
            step = .goals
            return true
        case .goals:
            step = .optionalDetails
            return true
        case .optionalDetails:
            guard calculateGoal() else { return false }
            step = .summary
            return true
        case .summary:
            return saveCompletedOnboarding()
        }
    }

    @discardableResult
    func skipOnboarding() -> Bool {
        guard let repository else {
            saveErrorMessage = "Preview에서는 저장할 수 없어요."
            return false
        }
        do {
            try repository.skipOnboarding()
            return true
        } catch {
            saveErrorMessage = "온보딩 상태를 저장하지 못했어요. 다시 시도해 주세요."
            return false
        }
    }

    private func calculateGoal() -> Bool {
        let parsed = parsedInput()
        let calculatorIssues = NutritionGoalCalculator.validate(
            input: parsed.input,
            referenceDate: referenceDate,
            calendar: calendar
        )
        issues = parsed.issues + calculatorIssues.filter { issue in
            !parsed.issues.contains(where: { $0.field == issue.field })
        }
        guard issues.isEmpty else { return false }
        do {
            calculation = try NutritionGoalCalculator.calculate(
                input: parsed.input,
                referenceDate: referenceDate,
                calendar: calendar
            )
            return true
        } catch {
            saveErrorMessage = "목표를 계산하지 못했어요. 입력값을 확인해 주세요."
            return false
        }
    }

    private func validate(fields: Set<ProfileField>) -> Bool {
        let parsed = parsedInput()
        let calculatorIssues = NutritionGoalCalculator.validate(
            input: parsed.input,
            referenceDate: referenceDate,
            calendar: calendar
        )
        var seenFields = Set<ProfileField>()
        issues = (parsed.issues + calculatorIssues)
            .filter { fields.contains($0.field) }
            .filter { seenFields.insert($0.field).inserted }
        return issues.isEmpty
    }

    private func saveCompletedOnboarding() -> Bool {
        guard calculateGoal(), let calculation else { return false }
        guard let repository else {
            saveErrorMessage = "Preview에서는 저장할 수 없어요."
            return false
        }
        let input = parsedInput().input
        let profile = UserProfile(
            calculationBasis: input.calculationBasis ?? .unspecified,
            birthYear: input.birthYear,
            heightCentimeters: input.heightCentimeters,
            weightKilograms: input.weightKilograms,
            activityLevel: input.activityLevel ?? .moderatelyActive,
            managementGoal: input.managementGoal ?? .balanced,
            goalIntensity: input.goalIntensity ?? .moderate,
            bodyFatPercentage: input.bodyFatPercentage,
            skeletalMuscleMassKilograms: input.skeletalMuscleMassKilograms,
            targetWeightKilograms: input.targetWeightKilograms,
            weeklyExerciseCount: input.weeklyExerciseCount,
            weeklyExerciseMinutes: input.weeklyExerciseMinutes,
            allergies: input.allergies,
            dietaryPreference: input.dietaryPreference,
            avoidedFoods: input.avoidedFoods,
            now: referenceDate
        )
        let goal = NutritionGoal(
            effectiveFrom: referenceDate,
            formula: calculation.formula,
            basalMetabolicRateKcal: calculation.basalMetabolicRateKcal,
            totalDailyEnergyExpenditureKcal: calculation.totalDailyEnergyExpenditureKcal,
            target: calculation.target,
            now: referenceDate
        )
        do {
            try repository.completeOnboarding(profile: profile, goal: goal)
            return true
        } catch {
            saveErrorMessage = "프로필과 목표를 저장하지 못했어요. 다시 시도해 주세요."
            return false
        }
    }

    private func parsedInput() -> (input: NutritionGoalInput, issues: [ProfileValidationIssue]) {
        var parseIssues: [ProfileValidationIssue] = []
        let input = NutritionGoalInput(
            calculationBasis: calculationBasis,
            birthYear: parseRequiredInt(birthYearText, field: .birthYear, issues: &parseIssues),
            heightCentimeters: parseRequiredDouble(heightText, field: .height, issues: &parseIssues),
            weightKilograms: parseRequiredDouble(weightText, field: .weight, issues: &parseIssues),
            activityLevel: activityLevel,
            managementGoal: managementGoal,
            goalIntensity: goalIntensity,
            bodyFatPercentage: parseOptionalDouble(bodyFatText, field: .bodyFatPercentage, issues: &parseIssues),
            skeletalMuscleMassKilograms: parseOptionalDouble(skeletalMuscleMassText, field: .skeletalMuscleMass, issues: &parseIssues),
            targetWeightKilograms: parseOptionalDouble(targetWeightText, field: .targetWeight, issues: &parseIssues),
            weeklyExerciseCount: parseOptionalInt(weeklyExerciseCountText, field: .weeklyExerciseCount, issues: &parseIssues),
            weeklyExerciseMinutes: parseOptionalInt(weeklyExerciseMinutesText, field: .weeklyExerciseMinutes, issues: &parseIssues),
            allergies: splitList(allergiesText),
            dietaryPreference: dietaryPreference,
            avoidedFoods: splitList(avoidedFoodsText)
        )
        return (input, parseIssues)
    }

    private func parseRequiredDouble(
        _ text: String,
        field: ProfileField,
        issues: inout [ProfileValidationIssue]
    ) -> Double? {
        let trimmed = normalized(text)
        guard !trimmed.isEmpty else { return nil }
        guard let value = Double(trimmed), value.isFinite else {
            issues.append(.init(field: field, message: "숫자로 입력해 주세요."))
            return nil
        }
        return value
    }

    private func parseRequiredInt(
        _ text: String,
        field: ProfileField,
        issues: inout [ProfileValidationIssue]
    ) -> Int? {
        let trimmed = normalized(text)
        guard !trimmed.isEmpty else { return nil }
        guard let value = Int(trimmed) else {
            issues.append(.init(field: field, message: "정수로 입력해 주세요."))
            return nil
        }
        return value
    }

    private func parseOptionalDouble(
        _ text: String,
        field: ProfileField,
        issues: inout [ProfileValidationIssue]
    ) -> Double? {
        let trimmed = normalized(text)
        guard !trimmed.isEmpty else { return nil }
        guard let value = Double(trimmed), value.isFinite else {
            issues.append(.init(field: field, message: "숫자로 입력하거나 비워 두세요."))
            return nil
        }
        return value
    }

    private func parseOptionalInt(
        _ text: String,
        field: ProfileField,
        issues: inout [ProfileValidationIssue]
    ) -> Int? {
        let trimmed = normalized(text)
        guard !trimmed.isEmpty else { return nil }
        guard let value = Int(trimmed) else {
            issues.append(.init(field: field, message: "정수로 입력하거나 비워 두세요."))
            return nil
        }
        return value
    }

    private func normalized(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: ".")
    }

    private func splitList(_ text: String) -> [String] {
        text.components(separatedBy: CharacterSet(charactersIn: ",\n"))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }
}
