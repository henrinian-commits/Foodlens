import SwiftData
import SwiftUI

struct HistoryView: View {
    @Environment(\.appContainer) private var appContainer
    @Environment(\.calendar) private var calendar
    @Query(sort: \NutritionGoal.effectiveFrom, order: .reverse) private var goals: [NutritionGoal]
    @Query(sort: \MealEntry.eatenAt) private var meals: [MealEntry]

    @State private var selectedDate = Calendar.autoupdatingCurrent.startOfDay(for: .now)
    @State private var foodEditorPresentation: FoodEditorPresentation?
    @State private var editingMeal: MealEntry?
    @State private var foodPendingDeletion: FoodEntry?
    @State private var mealPendingDeletion: MealEntry?
    @State private var errorMessage: String?

    private var selectedDayKey: String { LocalDayKey.make(for: selectedDate) }
    private var selectedMeals: [MealEntry] { meals.filter { $0.localDayKey == selectedDayKey } }
    private var selectedGoal: NutritionGoal? {
        let end = calendar.date(byAdding: .day, value: 1, to: selectedDate) ?? selectedDate
        return goals.first { $0.effectiveFrom < end }
    }
    private var summary: DailyNutritionSummary {
        DailyNutritionCalculator.calculate(for: selectedDate, meals: meals, goal: selectedGoal)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: DesignTokens.Spacing.standard) {
                    dateNavigator
                    if !selectedMeals.isEmpty || selectedGoal != nil {
                        DailyNutritionSummaryView(summary: summary)
                    }
                    addButton
                    mealSections
                }
                .padding(DesignTokens.Spacing.standard)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("기록")
            .sheet(item: $foodEditorPresentation) { presentation in
                FoodEditorView(repository: appContainer.repository, mode: presentation.mode)
            }
            .sheet(item: $editingMeal) { meal in
                MealEditorView(meal: meal, repository: appContainer.repository)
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

    private var dateNavigator: some View {
        AppCard {
            VStack(spacing: DesignTokens.Spacing.medium) {
                HStack {
                    dateButton(systemName: "chevron.left", label: "이전 날짜", offset: -1)
                    Spacer()
                    Text(selectedDate, format: .dateTime.month(.wide).day().weekday(.wide))
                        .font(.title3.bold())
                        .multilineTextAlignment(.center)
                    Spacer()
                    dateButton(systemName: "chevron.right", label: "다음 날짜", offset: 1)
                }
                DatePicker("날짜 선택", selection: $selectedDate, displayedComponents: .date)
                    .datePickerStyle(.compact)
            }
        }
    }

    private var addButton: some View {
        Button {
            foodEditorPresentation = FoodEditorPresentation(
                mode: .create(defaultDate: dateWithCurrentTime, existingMeals: selectedMeals, preselectedMeal: nil)
            )
        } label: {
            Label("이 날짜에 음식 추가", systemImage: "plus.circle.fill")
                .font(.headline)
                .frame(maxWidth: .infinity, minHeight: 48)
        }
        .buttonStyle(.borderedProminent)
    }

    @ViewBuilder
    private var mealSections: some View {
        if selectedMeals.isEmpty {
            AppCard {
                StatusView(
                    content: StatusContent(
                        symbol: "calendar.badge.clock",
                        title: "이 날짜에는 식사 기록이 없어요",
                        message: "다른 날짜를 선택하거나 음식을 직접 추가하세요."
                    )
                )
            }
        } else {
            ForEach(MealType.allCases, id: \.self) { type in
                let typedMeals = selectedMeals.filter { $0.mealType == type }.sorted { $0.eatenAt < $1.eatenAt }
                if !typedMeals.isEmpty {
                    Text(type.displayName).font(.headline).padding(.top, DesignTokens.Spacing.small)
                    ForEach(typedMeals) { meal in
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
                }
            }
        }
    }

    private func dateButton(systemName: String, label: String, offset: Int) -> some View {
        Button {
            selectedDate = calendar.date(byAdding: .day, value: offset, to: selectedDate) ?? selectedDate
        } label: {
            Image(systemName: systemName).frame(width: 44, height: 44)
        }
        .accessibilityLabel(label)
    }

    private var dateWithCurrentTime: Date {
        let time = calendar.dateComponents([.hour, .minute], from: .now)
        return calendar.date(bySettingHour: time.hour ?? 12, minute: time.minute ?? 0, second: 0, of: selectedDate) ?? selectedDate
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

struct HistoryView_Previews: PreviewProvider {
    static var previews: some View {
        Group {
            HistoryView().modelContainer(PreviewData.container).previewDisplayName("Recorded")
            HistoryView().modelContainer(PreviewData.emptyContainer).preferredColorScheme(.dark).previewDisplayName("Empty")
        }
    }
}
