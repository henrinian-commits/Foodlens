import SwiftUI

struct AnalysisResultView: View {
    @Bindable var coordinator: AnalysisCoordinator
    let existingMeals: [MealEntry]
    let onFinish: () -> Void
    @State private var editingCandidate: FoodCandidate?
    @State private var showsAddEditor = false
    @State private var showsSave = false

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: DesignTokens.Spacing.standard) {
                    imageHeader
                    summary
                    if coordinator.state == .partial { partialNotice }
                    ForEach(coordinator.candidates) { candidate in candidateCard(candidate) }
                    Button { showsAddEditor = true } label: {
                        Label("음식 직접 추가", systemImage: "plus.circle").frame(maxWidth: .infinity, minHeight: 44)
                    }.buttonStyle(.bordered)
                }.padding(DesignTokens.Spacing.standard)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("분석 결과")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("취소") { coordinator.cancel(); onFinish() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("저장") { validateAndSave() }.disabled(coordinator.candidates.isEmpty)
                }
            }
            .sheet(item: $editingCandidate) { candidate in
                CandidateEditorView(candidate: candidate, onSave: coordinator.updateCandidate)
            }
            .sheet(isPresented: $showsAddEditor) {
                CandidateEditorView(candidate: Self.emptyCandidate) { coordinator.addCandidate($0) }
            }
            .sheet(isPresented: $showsSave) {
                AnalysisSaveView(coordinator: coordinator, existingMeals: existingMeals, onSaved: onFinish)
            }
        }
    }

    private var imageHeader: some View {
        Group {
            if let data = coordinator.preparedImage?.jpegData, let image = UIImage(data: data) {
                Image(uiImage: image).resizable().scaledToFill().frame(height: 220).clipped()
                    .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Radius.card))
                    .accessibilityLabel("분석한 음식 사진")
            }
        }
    }

    private var summary: some View {
        AppCard {
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.small) {
                HStack { Text("감지 음식 \(coordinator.candidates.count)개").font(.headline); Spacer(); Text("\(coordinator.total.energyKcal, format: .number.precision(.fractionLength(0))) kcal").font(.title3.bold()) }
                Text("탄수화물 \(grams(coordinator.total.carbohydrateGrams)) · 단백질 \(grams(coordinator.total.proteinGrams)) · 지방 \(grams(coordinator.total.fatGrams))")
                    .font(.subheadline).foregroundStyle(.secondary)
                Text("모든 값은 사진 기반 추정값입니다.").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private var partialNotice: some View {
        Label("일부 음식은 확인이 필요해요.", systemImage: "exclamationmark.circle.fill")
            .foregroundStyle(.orange).frame(maxWidth: .infinity, alignment: .leading)
    }

    private func candidateCard(_ candidate: FoodCandidate) -> some View {
        AppCard {
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.small) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading) {
                        Text(candidate.name).font(.headline)
                        Text("약 \(candidate.portion.estimatedAmount, format: .number.precision(.fractionLength(0...1)))\(candidate.portion.unit.symbol) · \(candidate.confidenceLabel)")
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text("\(candidate.nutrition.energyKcal, format: .number.precision(.fractionLength(0))) kcal").font(.headline)
                }
                Text("범위 \(candidate.portion.minimumAmount, format: .number.precision(.fractionLength(0...1)))–\(candidate.portion.maximumAmount, format: .number.precision(.fractionLength(0...1)))\(candidate.portion.unit.symbol)")
                    .font(.caption).foregroundStyle(.secondary)
                Text("탄 \(grams(candidate.nutrition.carbohydrateGrams)) · 단 \(grams(candidate.nutrition.proteinGrams)) · 지 \(grams(candidate.nutrition.fatGrams))")
                    .font(.subheadline)
                if candidate.requiresConfirmation || coordinator.invalidCandidateIDs.contains(candidate.id) {
                    Label(candidate.validationMessage ?? "내용을 확인해 주세요.", systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote).foregroundStyle(.red)
                }
                HStack {
                    Button("편집") { editingCandidate = candidate }.buttonStyle(.bordered).frame(minHeight: 44)
                    Spacer()
                    Button("삭제", role: .destructive) { coordinator.deleteCandidate(id: candidate.id) }.frame(minHeight: 44)
                }
            }.accessibilityElement(children: .contain)
        }
    }

    private func validateAndSave() {
        coordinator.invalidCandidateIDs = Set(coordinator.candidates.compactMap { $0.validationMessage == nil ? nil : $0.id })
        if coordinator.invalidCandidateIDs.isEmpty { showsSave = true }
    }

    private func grams(_ value: Double) -> String { "\(value.formatted(.number.precision(.fractionLength(0...1))))g" }

    static var emptyCandidate: FoodCandidate {
        FoodCandidate(name: "", portion: .init(estimatedAmount: 100, minimumAmount: 100, maximumAmount: 100,
            unit: .gram), nutrition: .zero, confidence: 0, requiresConfirmation: true)
    }
}
