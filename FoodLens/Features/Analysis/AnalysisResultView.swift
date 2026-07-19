import SwiftUI

struct AnalysisResultView: View {
    @Bindable var coordinator: AnalysisCoordinator
    let existingMeals: [MealEntry]
    let onFinish: () -> Void
    @State private var editingCandidate: FoodCandidate?
    @State private var nutritionCandidate: FoodCandidate?
    @State private var showsAddEditor = false
    @State private var showsSave = false
    @State private var forcesManualNutritionEntry = false

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: DesignTokens.Spacing.standard) {
                    imageHeader
                    summary
                    if showsRecognitionReviewNotice { partialNotice }
                    accurateAnalysisAction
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
                    Button("저장") { validateAndSave() }.disabled(!coordinator.canSave)
                }
            }
            .sheet(item: $editingCandidate, onDismiss: {
                forcesManualNutritionEntry = false
            }) { candidate in
                CandidateEditorView(candidate: candidate) { edited in
                    if forcesManualNutritionEntry {
                        coordinator.applyManualCandidate(edited)
                    } else {
                        coordinator.updateCandidate(edited)
                    }
                }
            }
            .sheet(item: $nutritionCandidate) { candidate in
                NutritionSelectionView(coordinator: coordinator, candidate: candidate) { manualCandidate in
                    Task { @MainActor in
                        await Task.yield()
                        forcesManualNutritionEntry = true
                        editingCandidate = manualCandidate
                    }
                }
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
                Text("음식과 양은 사진 추정값이며, 영양값은 Seed 또는 식약처 기준 데이터로 계산됩니다.")
                    .font(.caption).foregroundStyle(.secondary)
                if coordinator.foodReviewCount + coordinator.portionReviewCount + coordinator.nutritionReviewCount > 0 {
                    Text("음식명 \(coordinator.foodReviewCount) · 중량 \(coordinator.portionReviewCount) · 영양정보 \(coordinator.nutritionReviewCount) 확인")
                        .font(.caption.bold()).foregroundStyle(.orange)
                }
            }
        }
    }

    private var partialNotice: some View {
        Label("일부 음식은 확인이 필요해요.", systemImage: "exclamationmark.circle.fill")
            .foregroundStyle(.orange).frame(maxWidth: .infinity, alignment: .leading)
    }

    private var showsRecognitionReviewNotice: Bool {
        coordinator.state == .partial
            && (!coordinator.warnings.isEmpty || coordinator.candidates.contains {
                $0.needsFoodReview || $0.needsPortionReview
            })
    }

    @ViewBuilder
    private var accurateAnalysisAction: some View {
        if coordinator.canAnalyzeAccurately {
            Button(action: coordinator.analyzeAccurately) {
                Label(
                    coordinator.allCandidatesHaveLowConfidence ? "신뢰도가 낮아요. 정밀하게 다시 분석" : "정밀하게 다시 분석",
                    systemImage: "sparkle.magnifyingglass"
                )
                .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.bordered)
        }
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
                    if candidate.nutritionState.isResolved {
                        Text("\(candidate.nutrition.energyKcal, format: .number.precision(.fractionLength(0))) kcal")
                            .font(.headline)
                    } else if candidate.nutritionState == .searching {
                        ProgressView()
                    }
                }
                Text("범위 \(candidate.portion.minimumAmount, format: .number.precision(.fractionLength(0...1)))–\(candidate.portion.maximumAmount, format: .number.precision(.fractionLength(0...1)))\(candidate.portion.unit.symbol)")
                    .font(.caption).foregroundStyle(.secondary)
                if candidate.nutritionState.isResolved {
                    Text("탄 \(grams(candidate.nutrition.carbohydrateGrams)) · 단 \(grams(candidate.nutrition.proteinGrams)) · 지 \(grams(candidate.nutrition.fatGrams))")
                        .font(.subheadline)
                    if let metadata = candidate.nutritionMetadata {
                        Text("\(metadata.foodName) · \(metadata.storedDisplayName)")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                } else {
                    Label(candidate.nutritionStatusMessage, systemImage: nutritionSymbol(candidate.nutritionState))
                        .font(.footnote).foregroundStyle(.orange)
                }
                if candidate.needsFoodReview {
                    Label("음식 이름을 확인해 주세요.", systemImage: "camera.metering.center.weighted")
                        .font(.footnote).foregroundStyle(.red)
                }
                if candidate.needsPortionReview {
                    Label("예상 중량을 확인해 주세요.", systemImage: "scalemass")
                        .font(.footnote).foregroundStyle(.red)
                }
                if coordinator.invalidCandidateIDs.contains(candidate.id),
                   !candidate.needsFoodReview,
                   !candidate.needsPortionReview,
                   !candidate.needsNutritionReview,
                   let message = candidate.validationMessage {
                    Label(message, systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote).foregroundStyle(.red)
                }
                HStack {
                    Button("음식·중량 편집") { editingCandidate = candidate }
                        .buttonStyle(.bordered).frame(minHeight: 44)
                    Button(nutritionActionTitle(candidate)) {
                        coordinator.beginNutritionEditing(candidateID: candidate.id)
                        nutritionCandidate = candidate
                    }
                        .buttonStyle(.bordered).frame(minHeight: 44)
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

    private func nutritionActionTitle(_ candidate: FoodCandidate) -> String {
        switch candidate.nutritionState {
        case .automaticMatch, .selectedMatch, .manual: "영양정보 변경"
        case .needsSelection: "영양정보 선택"
        default: "영양정보 찾기"
        }
    }

    private func nutritionSymbol(_ state: NutritionResolutionState) -> String {
        switch state {
        case .searching: "hourglass"
        case .unitMismatch: "arrow.left.arrow.right"
        case .notFound: "magnifyingglass"
        case .networkError: "wifi.exclamationmark"
        case .timeout: "clock.badge.exclamationmark"
        case .resourceUnavailable: "hourglass.badge.exclamationmark"
        case .cancelled: "xmark.circle"
        case .configurationError: "gear.badge.xmark"
        default: "exclamationmark.circle"
        }
    }

    static var emptyCandidate: FoodCandidate {
        FoodCandidate(name: "", portion: .init(estimatedAmount: 100, minimumAmount: 100, maximumAmount: 100,
            unit: .gram), nutrition: .zero, nutritionState: .manual,
            confidence: 0, requiresConfirmation: true)
    }
}
