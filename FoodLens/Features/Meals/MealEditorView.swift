import SwiftUI

struct MealEditorView: View {
    @Environment(\.dismiss) private var dismiss
    let meal: MealEntry
    let repository: SwiftDataRepository?

    @State private var mealType: MealType
    @State private var eatenAt: Date
    @State private var note: String
    @State private var editingFood: FoodEntry?
    @State private var showsAddFood = false
    @State private var foodPendingDeletion: FoodEntry?
    @State private var showsMealDeletion = false
    @State private var errorMessage: String?

    init(meal: MealEntry, repository: SwiftDataRepository?) {
        self.meal = meal
        self.repository = repository
        _mealType = State(initialValue: meal.mealType)
        _eatenAt = State(initialValue: meal.eatenAt)
        _note = State(initialValue: meal.note)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: DesignTokens.Spacing.standard) {
                    detailsCard
                    foodsCard
                    deleteCard
                }
                .padding(DesignTokens.Spacing.standard)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("식사 편집")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("취소") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("저장", action: saveMeal)
                }
            }
            .sheet(item: $editingFood) { food in
                FoodEditorView(repository: repository, mode: .edit(food: food))
            }
            .sheet(isPresented: $showsAddFood) {
                FoodEditorView(
                    repository: repository,
                    mode: .create(defaultDate: meal.eatenAt, existingMeals: [meal], preselectedMeal: meal)
                )
            }
            .alert("음식을 삭제할까요?", isPresented: foodDeleteAlert) {
                Button("취소", role: .cancel) { foodPendingDeletion = nil }
                Button("음식 삭제", role: .destructive, action: deleteFood)
            } message: {
                Text(foodDeletionMessage)
            }
            .alert("식사 전체를 삭제할까요?", isPresented: $showsMealDeletion) {
                Button("취소", role: .cancel) {}
                Button("식사 전체 삭제", role: .destructive, action: deleteMeal)
            } message: {
                Text("이 식사에 포함된 모든 음식도 함께 삭제됩니다.")
            }
            .safeAreaInset(edge: .bottom) {
                if let errorMessage {
                    Text(errorMessage)
                        .font(.footnote)
                        .foregroundStyle(.red)
                        .padding()
                        .frame(maxWidth: .infinity)
                        .background(.bar)
                }
            }
        }
        .tint(DesignTokens.Color.accent)
    }

    private var detailsCard: some View {
        AppCard {
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.standard) {
                Text("식사 정보").font(.headline)
                Picker("식사 유형", selection: $mealType) {
                    ForEach(MealType.allCases, id: \.self) { type in
                        Text(type.displayName).tag(type)
                    }
                }
                .pickerStyle(.segmented)
                DatePicker("날짜와 시간", selection: $eatenAt, displayedComponents: [.date, .hourAndMinute])
                TextField("메모 (선택)", text: $note, axis: .vertical)
                    .padding(DesignTokens.Spacing.medium)
                    .frame(minHeight: 44)
                    .background(Color(uiColor: .tertiarySystemFill))
                    .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Radius.control))
            }
        }
    }

    private var foodsCard: some View {
        AppCard {
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.small) {
                Text("음식").font(.headline)
                ForEach(meal.foods.sorted { $0.createdAt < $1.createdAt }) { food in
                    HStack {
                        Button {
                            editingFood = food
                        } label: {
                            VStack(alignment: .leading, spacing: DesignTokens.Spacing.xSmall) {
                                Text(food.name).font(.body.weight(.semibold))
                                Text("\(food.nutritionSnapshot.energyKcal.formatted(.number.precision(.fractionLength(0)))) kcal · \(food.portion.estimatedAmount.formatted(.number.precision(.fractionLength(0...1)))) \(food.portion.unit.symbol)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        }
                        .buttonStyle(.plain)
                        Button(role: .destructive) {
                            foodPendingDeletion = food
                        } label: {
                            Image(systemName: "trash").frame(width: 44, height: 44)
                        }
                        .accessibilityLabel("\(food.name) 삭제")
                    }
                }
                Divider()
                Button { showsAddFood = true } label: {
                    Label("이 식사에 음식 추가", systemImage: "plus.circle.fill")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
            }
        }
    }

    private var deleteCard: some View {
        Button(role: .destructive) { showsMealDeletion = true } label: {
            Label("식사 전체 삭제", systemImage: "trash")
                .frame(maxWidth: .infinity, minHeight: 44)
        }
        .buttonStyle(.bordered)
        .tint(.red)
    }

    private var foodDeleteAlert: Binding<Bool> {
        Binding(get: { foodPendingDeletion != nil }, set: { if !$0 { foodPendingDeletion = nil } })
    }

    private var foodDeletionMessage: String {
        meal.foods.count == 1
            ? "이 식사의 마지막 음식이므로 식사 기록도 함께 삭제됩니다."
            : "선택한 음식만 삭제되며 다른 음식은 유지됩니다."
    }

    private func saveMeal() {
        guard let repository else { return setError() }
        meal.updateDetails(mealType: mealType, eatenAt: eatenAt, note: note)
        do {
            try repository.saveChanges()
            dismiss()
        } catch {
            errorMessage = "식사 변경사항을 저장하지 못했어요."
        }
    }

    private func deleteFood() {
        guard let repository, let food = foodPendingDeletion else { return setError() }
        let removesMeal = meal.foods.count == 1
        do {
            try repository.deleteFood(food, from: meal)
            foodPendingDeletion = nil
            if removesMeal { dismiss() }
        } catch {
            errorMessage = "음식을 삭제하지 못했어요."
        }
    }

    private func deleteMeal() {
        guard let repository else { return setError() }
        do {
            try repository.deleteMeal(meal)
            dismiss()
        } catch {
            errorMessage = "식사를 삭제하지 못했어요."
        }
    }

    private func setError() {
        errorMessage = "저장소를 사용할 수 없어요."
    }
}

struct MealEditorView_Previews: PreviewProvider {
    static var previews: some View {
        MealEditorView(meal: PreviewData.sampleMeal, repository: nil)
            .modelContainer(PreviewData.container)
    }
}
