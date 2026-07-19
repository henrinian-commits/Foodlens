import SwiftUI

struct CandidateEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var model: CandidateEditorModel
    let onSave: (FoodCandidate) -> Void

    init(candidate: FoodCandidate, onSave: @escaping (FoodCandidate) -> Void) {
        _model = State(initialValue: CandidateEditorModel(candidate: candidate))
        self.onSave = onSave
    }

    var body: some View {
        @Bindable var model = model
        NavigationStack {
            Form {
                Section("음식") { TextField("음식 이름", text: $model.name) }
                Section("양") {
                    TextField("예상 중량 또는 용량", text: $model.amount).keyboardType(.decimalPad)
                    Picker("단위", selection: $model.unit) {
                        ForEach(PortionUnit.allCases, id: \.self) { Text($0.symbol).tag($0) }
                    }.pickerStyle(.segmented)
                    HStack {
                        TextField("최소", text: $model.minimum).keyboardType(.decimalPad)
                        TextField("최대", text: $model.maximum).keyboardType(.decimalPad)
                    }
                    TextField("개수 또는 제공량", text: $model.count).keyboardType(.decimalPad)
                }
                Section("영양 정보") {
                    nutrientField("칼로리 (kcal)", text: $model.energy)
                    nutrientField("탄수화물 (g)", text: $model.carbohydrate)
                    nutrientField("단백질 (g)", text: $model.protein)
                    nutrientField("지방 (g)", text: $model.fat)
                    Text("확정된 기준 영양정보가 있으면 중량 변경 시 자동으로 다시 계산됩니다.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                if let message = model.errorMessage { Section { Text(message).foregroundStyle(.red) } }
            }
            .navigationTitle("음식 편집")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("취소") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("완료") { if let candidate = model.candidate() { onSave(candidate); dismiss() } }
                }
            }
        }
    }

    private func nutrientField(_ title: String, text: Binding<String>) -> some View {
        TextField(title, text: text).keyboardType(.decimalPad)
    }
}
