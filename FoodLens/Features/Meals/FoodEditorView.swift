import SwiftUI

struct FoodEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var model: FoodEditorViewModel
    @FocusState private var keyboardFocused: Bool

    init(repository: SwiftDataRepository?, mode: FoodEditorMode) {
        _model = State(initialValue: FoodEditorViewModel(repository: repository, mode: mode))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: DesignTokens.Spacing.standard) {
                    if !model.isEditing { destinationCard }
                    identityCard
                    portionCard
                    nutritionCard
                    guidanceCard
                }
                .padding(DesignTokens.Spacing.standard)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle(model.isEditing ? "음식 수정" : "음식 직접 추가")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("취소") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("저장") {
                        keyboardFocused = false
                        if model.save() { dismiss() }
                    }
                    .disabled(model.isSaving || model.didSave)
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("완료") { keyboardFocused = false }
                }
            }
            .safeAreaInset(edge: .bottom) {
                if let message = model.saveErrorMessage {
                    Text(message)
                        .font(.footnote)
                        .foregroundStyle(.red)
                        .multilineTextAlignment(.center)
                        .padding(DesignTokens.Spacing.medium)
                        .frame(maxWidth: .infinity)
                        .background(.bar)
                }
            }
        }
        .tint(DesignTokens.Color.accent)
        .interactiveDismissDisabled(model.isSaving)
    }

    private var identityCard: some View {
        AppCard {
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.standard) {
                inputField(
                    title: "음식 이름",
                    text: binding(\.name),
                    prompt: "예: 현미밥",
                    field: .name,
                    keyboard: .default
                )
            }
        }
    }

    private var destinationCard: some View {
        AppCard {
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.medium) {
                Text("추가 위치").font(.headline)
                if model.isDestinationLocked, let meal = model.selectedMeal {
                    selectedMealSummary(meal)
                } else {
                    HStack(spacing: DesignTokens.Spacing.small) {
                        destinationButton("새 식사로 추가", selected: model.destination == .newMeal) {
                            model.destination = .newMeal
                        }
                        destinationButton("기존 식사에 추가", selected: model.destination != .newMeal) {
                            if let first = model.existingMeals.first {
                                model.destination = .existingMeal(first.id)
                            }
                        }
                        .disabled(model.existingMeals.isEmpty)
                    }
                    if model.destination == .newMeal {
                        newMealFields
                    } else {
                        existingMealList
                    }
                }
                if let message = model.message(for: .destination) {
                    Text(message).font(.caption).foregroundStyle(.red)
                }
            }
        }
    }

    private var newMealFields: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.standard) {
            Divider()
            Text("식사 유형").font(.subheadline.weight(.semibold))
            Picker("식사 유형", selection: binding(\.mealType)) {
                ForEach(MealType.allCases, id: \.self) { type in
                    Text(type.displayName).tag(type)
                }
            }
            .pickerStyle(.segmented)
            DatePicker("날짜와 시간", selection: binding(\.eatenAt), displayedComponents: [.date, .hourAndMinute])
                .font(.subheadline.weight(.semibold))
        }
    }

    private var existingMealList: some View {
        VStack(spacing: DesignTokens.Spacing.small) {
            Divider()
            ForEach(model.existingMeals) { meal in
                Button {
                    model.destination = .existingMeal(meal.id)
                } label: {
                    HStack {
                        selectedMealSummary(meal)
                        Spacer()
                        Image(systemName: model.selectedMeal?.id == meal.id ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(model.selectedMeal?.id == meal.id ? DesignTokens.Color.accent : .secondary)
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityValue(model.selectedMeal?.id == meal.id ? "선택됨" : "선택 안 됨")
            }
        }
    }

    private func selectedMealSummary(_ meal: MealEntry) -> some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.xSmall) {
            Text("\(meal.mealType.displayName) · \(meal.eatenAt.formatted(date: .omitted, time: .shortened))")
                .font(.subheadline.weight(.semibold))
            Text("음식 \(meal.foods.count)개 · \(meal.nutritionTotal.energyKcal.formatted(.number.precision(.fractionLength(0)))) kcal")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func destinationButton(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(selected ? DesignTokens.Color.accent.opacity(0.14) : Color(uiColor: .tertiarySystemFill))
                .foregroundStyle(selected ? DesignTokens.Color.accent : .primary)
                .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Radius.control))
        }
        .buttonStyle(.plain)
    }

    private var portionCard: some View {
        AppCard {
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.standard) {
                Text("양").font(.headline)
                inputField(
                    title: "중량 또는 용량",
                    text: binding(\.amountText),
                    prompt: "0",
                    field: .amount,
                    suffix: model.portionUnit.symbol
                )
                Picker("단위", selection: binding(\.portionUnit)) {
                    Text("그램 (g)").tag(PortionUnit.gram)
                    Text("밀리리터 (ml)").tag(PortionUnit.milliliter)
                }
                .pickerStyle(.segmented)
                Divider()
                inputField(
                    title: "개수 또는 제공량",
                    text: binding(\.servingCountText),
                    prompt: "1",
                    field: .servingCount,
                    suffix: "회"
                )
            }
        }
    }

    private var nutritionCard: some View {
        AppCard {
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.standard) {
                Text("영양정보").font(.headline)
                inputField(title: "칼로리", text: binding(\.energyText), prompt: "0", field: .energy, suffix: "kcal")
                Divider()
                inputField(title: "탄수화물", text: binding(\.carbohydrateText), prompt: "0", field: .carbohydrate, suffix: "g")
                Divider()
                inputField(title: "단백질", text: binding(\.proteinText), prompt: "0", field: .protein, suffix: "g")
                Divider()
                inputField(title: "지방", text: binding(\.fatText), prompt: "0", field: .fat, suffix: "g")
            }
        }
    }

    private var guidanceCard: some View {
        AppCard {
            Label {
                Text("양을 바꿔도 입력한 영양값을 자동 비례 계산하지 않아요. 포장지나 신뢰할 수 있는 기준값을 확인해 함께 수정하세요.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } icon: {
                Image(systemName: "info.circle.fill")
                    .foregroundStyle(DesignTokens.Color.accent)
            }
        }
    }

    private func inputField(
        title: String,
        text: Binding<String>,
        prompt: String,
        field: FoodInputField,
        suffix: String? = nil,
        keyboard: UIKeyboardType = .decimalPad
    ) -> some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.small) {
            Text(title).font(.subheadline.weight(.semibold))
            HStack {
                TextField(prompt, text: text)
                    .keyboardType(keyboard)
                    .focused($keyboardFocused)
                    .accessibilityLabel(title)
                if let suffix {
                    Text(suffix).foregroundStyle(.secondary)
                }
            }
            .padding(DesignTokens.Spacing.medium)
            .frame(minHeight: 44)
            .background(Color(uiColor: .tertiarySystemFill))
            .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Radius.control, style: .continuous))
            if let message = model.message(for: field) {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .accessibilityLabel("입력 오류: \(message)")
            }
        }
    }

    private func binding<Value>(_ keyPath: ReferenceWritableKeyPath<FoodEditorViewModel, Value>) -> Binding<Value> {
        Binding(get: { model[keyPath: keyPath] }, set: { model[keyPath: keyPath] = $0 })
    }
}

struct FoodEditorView_Previews: PreviewProvider {
    static var previews: some View {
        FoodEditorView(repository: nil, mode: .create(defaultDate: .now, existingMeals: [], preselectedMeal: nil))
            .modelContainer(PreviewData.emptyContainer)
    }
}
