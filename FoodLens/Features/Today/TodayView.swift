import SwiftData
import SwiftUI

struct TodayNutritionPresentation {
    let consumed: NutritionFacts
    let target: NutritionFacts?

    init(consumed: NutritionFacts = .zero, goal: NutritionGoal?) {
        self.consumed = consumed
        target = goal?.target
    }

    var remainingEnergyKcal: Double? {
        target.map { max($0.energyKcal - consumed.energyKcal, 0) }
    }

    var nutrientItems: [TodayNutrientItem] {
        guard let target else { return [] }
        return [
            .init(id: "carbohydrate", current: consumed.carbohydrateGrams, target: target.carbohydrateGrams),
            .init(id: "protein", current: consumed.proteinGrams, target: target.proteinGrams),
            .init(id: "fat", current: consumed.fatGrams, target: target.fatGrams)
        ]
    }
}

struct TodayNutrientItem: Identifiable {
    let id: String
    let current: Double
    let target: Double
}

struct TodayView: View {
    @Environment(\.appContainer) private var appContainer
    @Query(sort: \NutritionGoal.effectiveFrom, order: .reverse) private var goals: [NutritionGoal]
    @Query(sort: \MealEntry.eatenAt, order: .reverse) private var meals: [MealEntry]

    let onOpenSettings: () -> Void
    @State private var foodEditorPresentation: FoodEditorPresentation?
    @State private var editingMeal: MealEntry?
    @State private var foodPendingDeletion: FoodEntry?
    @State private var mealPendingDeletion: MealEntry?
    @State private var errorMessage: String?
    @State private var isCaptureFlowPresented = false

    init(onOpenSettings: @escaping () -> Void = {}) {
        self.onOpenSettings = onOpenSettings
    }

    private var today: Date { .now }
    private var currentGoal: NutritionGoal? { goals.first { $0.effectiveFrom <= today } }
    private var dayKey: String { LocalDayKey.make(for: today) }
    private var todayMeals: [MealEntry] { meals.filter { $0.localDayKey == dayKey } }
    private var summary: DailyNutritionSummary {
        DailyNutritionCalculator.calculate(for: today, meals: meals, goal: currentGoal)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: DesignTokens.Spacing.standard) {
                    dateHeader
                    if currentGoal == nil { noGoalCard }
                    if summary.mealCount > 0 || currentGoal != nil {
                        DailyNutritionSummaryView(summary: summary)
                    }
                    addActions
                    mealSections
                    recentMeals
                }
                .padding(.horizontal, DesignTokens.Spacing.standard)
                .padding(.bottom, DesignTokens.Spacing.large)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("오늘")
            .sheet(item: $foodEditorPresentation) { presentation in
                FoodEditorView(repository: appContainer.repository, mode: presentation.mode)
            }
            .sheet(item: $editingMeal) { meal in
                MealEditorView(meal: meal, repository: appContainer.repository)
            }
            .fullScreenCover(isPresented: $isCaptureFlowPresented) {
                CaptureFlowView(
                    analyzers: appContainer.foodImageAnalyzers,
                    nutritionRepository: appContainer.nutritionRepository,
                    repository: appContainer.repository,
                    existingMeals: meals
                )
            }
            .alert("식사를 삭제할까요?", isPresented: deleteAlert) {
                Button("취소", role: .cancel) { mealPendingDeletion = nil }
                Button("식사 전체 삭제", role: .destructive, action: deleteMeal)
            } message: {
                Text("이 식사에 포함된 모든 음식도 함께 삭제됩니다.")
            }
            .alert("음식을 삭제할까요?", isPresented: foodDeleteAlert) {
                Button("취소", role: .cancel) { foodPendingDeletion = nil }
                Button("음식 삭제", role: .destructive, action: deleteFood)
            } message: {
                Text(foodDeletionMessage)
            }
            .alert("작업을 완료하지 못했어요", isPresented: errorAlert) {
                Button("확인", role: .cancel) { errorMessage = nil }
            } message: {
                Text(errorMessage ?? "잠시 후 다시 시도해 주세요.")
            }
        }
    }

    private var dateHeader: some View {
        Text(today, format: .dateTime.year().month(.wide).day().weekday(.wide))
            .font(.title3.bold())
            .foregroundStyle(.secondary)
            .accessibilityLabel("오늘, \(today.formatted(date: .complete, time: .omitted))")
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
                Button("설정에서 프로필 작성", action: onOpenSettings)
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .accessibilityHint("설정 탭으로 이동합니다")
            }
        }
    }

    private var addActions: some View {
        VStack(spacing: DesignTokens.Spacing.small) {
            Button {
                isCaptureFlowPresented = true
            } label: {
                Label("음식 사진 분석", systemImage: "camera.viewfinder")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 48)
            }
            .buttonStyle(.borderedProminent)
            .accessibilityHint("카메라로 촬영하거나 사진 보관함에서 선택합니다")

            Button {
                foodEditorPresentation = FoodEditorPresentation(
                    mode: .create(defaultDate: today, existingMeals: todayMeals, preselectedMeal: nil)
                )
            } label: {
                Label("음식 직접 추가", systemImage: "plus.circle.fill")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 48)
            }
            .buttonStyle(.bordered)
            .accessibilityHint("음식과 영양정보를 직접 입력합니다")
        }
    }

    @ViewBuilder
    private var mealSections: some View {
        if todayMeals.isEmpty {
            AppCard {
                StatusView(
                    content: StatusContent(
                        symbol: "fork.knife",
                        title: "오늘 기록한 식사가 없어요",
                        message: "음식 직접 추가로 첫 식사를 기록해 보세요."
                    )
                )
            }
        } else {
            ForEach(MealType.allCases, id: \.self) { type in
                let typedMeals = todayMeals.filter { $0.mealType == type }.sorted { $0.eatenAt < $1.eatenAt }
                if !typedMeals.isEmpty {
                    Text(type.displayName).font(.headline).padding(.top, DesignTokens.Spacing.small)
                    ForEach(typedMeals) { meal in mealCard(meal) }
                }
            }
        }
    }

    @ViewBuilder
    private var recentMeals: some View {
        if !meals.isEmpty {
            Text("최근 식사").font(.headline).padding(.top, DesignTokens.Spacing.small)
            AppCard {
                VStack(spacing: DesignTokens.Spacing.medium) {
                    ForEach(Array(meals.prefix(3))) { meal in
                        Button { editingMeal = meal } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: DesignTokens.Spacing.xSmall) {
                                    Text(meal.foods.map(\.name).joined(separator: ", "))
                                        .lineLimit(1)
                                        .foregroundStyle(.primary)
                                    Text("\(meal.mealType.displayName) · \(meal.eatenAt.formatted(date: .abbreviated, time: .shortened))")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text("\(meal.nutritionTotal.energyKcal.formatted(.number.precision(.fractionLength(0)))) kcal")
                                    .font(.subheadline.monospacedDigit())
                                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                            }
                            .frame(minHeight: 44)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private func mealCard(_ meal: MealEntry) -> some View {
        MealCardView(
            meal: meal,
            onEditMeal: { editingMeal = meal },
            onAddFood: {
                foodEditorPresentation = FoodEditorPresentation(
                    mode: .create(defaultDate: meal.eatenAt, existingMeals: [meal], preselectedMeal: meal)
                )
            },
            onDeleteMeal: { mealPendingDeletion = meal },
            onEditFood: { food in
                foodEditorPresentation = FoodEditorPresentation(mode: .edit(food: food))
            },
            onDeleteFood: { foodPendingDeletion = $0 }
        )
    }

    private var deleteAlert: Binding<Bool> {
        Binding(get: { mealPendingDeletion != nil }, set: { if !$0 { mealPendingDeletion = nil } })
    }

    private var errorAlert: Binding<Bool> {
        Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })
    }

    private var foodDeleteAlert: Binding<Bool> {
        Binding(get: { foodPendingDeletion != nil }, set: { if !$0 { foodPendingDeletion = nil } })
    }

    private var foodDeletionMessage: String {
        foodPendingDeletion?.meal?.foods.count == 1
            ? "이 식사의 마지막 음식이므로 식사 기록도 함께 삭제됩니다."
            : "선택한 음식만 삭제되며 다른 음식은 유지됩니다."
    }

    private func deleteMeal() {
        guard let meal = mealPendingDeletion, let repository = appContainer.repository else {
            errorMessage = "저장소를 사용할 수 없어요."
            return
        }
        do {
            try repository.deleteMeal(meal)
            mealPendingDeletion = nil
        } catch {
            errorMessage = "식사를 삭제하지 못했어요."
        }
    }

    private func deleteFood() {
        guard let food = foodPendingDeletion,
              let meal = food.meal,
              let repository = appContainer.repository else {
            errorMessage = "저장소를 사용할 수 없어요."
            return
        }
        do {
            try repository.deleteFood(food, from: meal)
            foodPendingDeletion = nil
        } catch {
            errorMessage = "음식을 삭제하지 못했어요."
        }
    }
}

struct TodayView_Previews: PreviewProvider {
    static var previews: some View {
        Group {
            TodayView().modelContainer(PreviewData.container).previewDisplayName("Recorded")
            TodayView().modelContainer(PreviewData.emptyContainer).preferredColorScheme(.dark).previewDisplayName("Empty")
        }
    }
}
