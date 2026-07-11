import SwiftData
import SwiftUI

struct TodayNutritionPresentation {
    let consumed: NutritionFacts
    let target: NutritionFacts?

    init(consumed: NutritionFacts = .zero, goal: NutritionGoal?) {
        self.consumed = consumed
        self.target = goal?.target
    }

    var remainingEnergyKcal: Double? {
        target.map { max($0.energyKcal - consumed.energyKcal, 0) }
    }

    var nutrientItems: [TodayNutrientItem] {
        guard let target else { return [] }
        return [
            TodayNutrientItem(
                id: "carbohydrate",
                name: "탄수화물",
                current: consumed.carbohydrateGrams,
                target: target.carbohydrateGrams,
                tint: DesignTokens.Color.carbohydrate
            ),
            TodayNutrientItem(
                id: "protein",
                name: "단백질",
                current: consumed.proteinGrams,
                target: target.proteinGrams,
                tint: DesignTokens.Color.protein
            ),
            TodayNutrientItem(
                id: "fat",
                name: "지방",
                current: consumed.fatGrams,
                target: target.fatGrams,
                tint: DesignTokens.Color.fat
            )
        ]
    }
}

struct TodayNutrientItem: Identifiable {
    let id: String
    let name: String
    let current: Double
    let target: Double
    let tint: Color
}

struct TodayView: View {
    @Query(sort: \NutritionGoal.effectiveFrom, order: .reverse) private var goals: [NutritionGoal]
    let onOpenSettings: () -> Void

    init(onOpenSettings: @escaping () -> Void = {}) {
        self.onOpenSettings = onOpenSettings
    }

    private var currentGoal: NutritionGoal? {
        goals.first { $0.effectiveFrom <= .now }
    }

    private var presentation: TodayNutritionPresentation {
        TodayNutritionPresentation(goal: currentGoal)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: DesignTokens.Spacing.standard) {
                    if presentation.target == nil {
                        noGoalCard
                    } else {
                        calorieGoalCard
                        nutritionGoalCard
                    }
                    mealCard
                }
                .padding(.horizontal, DesignTokens.Spacing.standard)
                .padding(.bottom, DesignTokens.Spacing.large)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("오늘")
        }
    }

    private var noGoalCard: some View {
        AppCard {
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.medium) {
                Label("개인 목표가 아직 없어요", systemImage: "scope")
                    .font(.headline)
                    .foregroundStyle(DesignTokens.Color.accent)
                Text("프로필을 설정하면 개인 목표를 확인할 수 있어요.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Button("설정에서 프로필 작성") {
                    onOpenSettings()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .accessibilityHint("설정 탭으로 이동합니다")
            }
        }
    }

    private var calorieGoalCard: some View {
        AppCard {
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.medium) {
                Text("오늘의 에너지")
                    .font(.headline)
                HStack(alignment: .firstTextBaseline, spacing: DesignTokens.Spacing.small) {
                    Text(presentation.consumed.energyKcal, format: .number.precision(.fractionLength(0)))
                        .font(.system(.largeTitle, design: .rounded, weight: .bold))
                        .foregroundStyle(DesignTokens.Color.accent)
                    if let target = presentation.target {
                        Text("/ \(target.energyKcal.formatted(.number.precision(.fractionLength(0)))) kcal")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                }
                if let remaining = presentation.remainingEnergyKcal {
                    Text("오늘 목표 기준 약 \(remaining.formatted(.number.precision(.fractionLength(0)))) kcal가 남아 있어요.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            .accessibilityElement(children: .combine)
        }
    }

    private var nutritionGoalCard: some View {
        AppCard {
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.standard) {
                Text("탄수화물 · 단백질 · 지방")
                    .font(.headline)
                ForEach(presentation.nutrientItems) { item in
                    NutritionProgressView(
                        item: NutrientProgressItem(
                            id: item.id,
                            name: item.name,
                            current: item.current,
                            target: item.target,
                            unit: "g",
                            tint: item.tint
                        )
                    )
                }
            }
        }
    }

    private var mealCard: some View {
        AppCard {
            StatusView(
                content: StatusContent(
                    symbol: "fork.knife",
                    title: "오늘 기록한 식사가 없어요",
                    message: "음식 기록 기능은 다음 구현 단계에서 연결됩니다."
                )
            )
        }
    }
}

struct TodayView_Previews: PreviewProvider {
    static var previews: some View {
        Group {
            TodayView()
                .modelContainer(PreviewData.container)
                .preferredColorScheme(.light)
                .previewDisplayName("Goal")

            TodayView()
                .modelContainer(PreviewData.emptyContainer)
                .preferredColorScheme(.dark)
                .dynamicTypeSize(.accessibility2)
                .previewDisplayName("No Goal")
        }
    }
}
