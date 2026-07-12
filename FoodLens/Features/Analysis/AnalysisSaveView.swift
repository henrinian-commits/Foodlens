import SwiftUI

struct AnalysisSaveView: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var coordinator: AnalysisCoordinator
    let existingMeals: [MealEntry]
    let onSaved: () -> Void
    @State private var destination: AnalysisSaveDestination = .newMeal
    @State private var mealType: MealType = .snack
    @State private var eatenAt = Date.now

    var body: some View {
        NavigationStack {
            Form {
                Section("저장 위치") {
                    Picker("저장 방식", selection: $destination) {
                        Text("새 식사").tag(AnalysisSaveDestination.newMeal)
                        if !existingMeals.isEmpty { Text("기존 식사에 추가").tag(existingDestination) }
                    }.pickerStyle(.segmented)
                    if case .existingMeal = destination {
                        Picker("기존 식사", selection: $destination) {
                            ForEach(existingMeals) { meal in
                                Text("\(meal.mealType.displayName) · \(meal.eatenAt.formatted(date: .omitted, time: .shortened))")
                                    .tag(AnalysisSaveDestination.existingMeal(meal.id))
                            }
                        }
                    }
                }
                if destination == .newMeal {
                    Section("식사 정보") {
                        Picker("식사 유형", selection: $mealType) {
                            ForEach(MealType.allCases, id: \.self) { Text($0.displayName).tag($0) }
                        }
                        DatePicker("날짜와 시간", selection: $eatenAt)
                    }
                }
                Section { Text("\(coordinator.candidates.count)개 음식을 하나의 식사로 저장합니다.").foregroundStyle(.secondary) }
                if let message = coordinator.saveErrorMessage { Section { Text(message).foregroundStyle(.red) } }
            }
            .navigationTitle("식사 저장")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("취소") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("저장") {
                        if coordinator.save(destination: destination, mealType: mealType, eatenAt: eatenAt, existingMeals: existingMeals) {
                            dismiss(); onSaved()
                        }
                    }.disabled(!coordinator.canSave)
                }
            }
            .interactiveDismissDisabled(coordinator.isSaving)
            .overlay { if coordinator.isSaving { ProgressView("저장 중").padding().background(.regularMaterial) } }
        }
    }

    private var existingDestination: AnalysisSaveDestination {
        if case .existingMeal = destination { return destination }
        return .existingMeal(existingMeals[0].id)
    }
}
