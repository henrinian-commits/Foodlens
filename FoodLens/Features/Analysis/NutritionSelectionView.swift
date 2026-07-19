import SwiftUI

struct NutritionSelectionView: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var coordinator: AnalysisCoordinator
    let candidateID: UUID
    let originalCandidate: FoodCandidate
    let onManualEntry: (FoodCandidate) -> Void
    @State private var searchTerm: String

    init(
        coordinator: AnalysisCoordinator,
        candidate: FoodCandidate,
        onManualEntry: @escaping (FoodCandidate) -> Void
    ) {
        self.coordinator = coordinator
        candidateID = candidate.id
        originalCandidate = candidate
        self.onManualEntry = onManualEntry
        _searchTerm = State(initialValue: candidate.name)
    }

    var body: some View {
        NavigationStack {
            List {
                Section("사진 분석 결과") {
                    LabeledContent("음식", value: candidate?.originalName ?? originalCandidate.originalName)
                    LabeledContent("예상량", value: portionText)
                }

                Section("검색어") {
                    TextField("식약처 검색어", text: $searchTerm)
                    Button("다시 검색") {
                        coordinator.searchNutrition(candidateID: candidateID, searchTerm: searchTerm)
                    }
                    .disabled(searchTerm.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    if canSearchCoreFood {
                        Button("기본 음식으로 검색") {
                            coordinator.searchNutritionUsingCoreFood(candidateID: candidateID)
                        }
                    }
                }

                statusSection

                Section {
                    Button("영양정보 직접 입력") {
                        if let candidate { onManualEntry(candidate) }
                        dismiss()
                    }
                    Button("음식 삭제", role: .destructive) {
                        coordinator.deleteCandidate(id: candidateID)
                        dismiss()
                    }
                }
            }
            .navigationTitle("영양정보 선택")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("취소") {
                        coordinator.restoreCandidate(originalCandidate)
                        dismiss()
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var statusSection: some View {
        switch candidate?.nutritionState {
        case .searching:
            Section { HStack { ProgressView(); Text("식약처 영양정보 검색 중") } }
        case .needsSelection:
            Section("영양정보를 선택해 주세요") {
                if !missingModifiers.isEmpty {
                    Text("누락된 수식어: \(missingModifiers.joined(separator: ", "))")
                        .font(.footnote)
                        .foregroundStyle(.orange)
                }
                matchRows
            }
        case .automaticMatch, .selectedMatch:
            Section("현재 영양정보") {
                if let match = candidate?.nutritionMatches.first { matchRow(match, selectable: false) }
            }
        case .unitMismatch:
            Section {
                Label("사진 예상 단위와 식약처 기준 단위가 달라 자동 계산하지 않았어요.", systemImage: "arrow.left.arrow.right")
                    .foregroundStyle(.orange)
                matchRows
            } header: { Text("중량 단위를 확인해 주세요") }
        case .notFound:
            Section {
                Label("검색어를 바꾸거나 직접 입력해 주세요.", systemImage: "magnifyingglass")
            } header: { Text("영양정보를 찾지 못했어요") }
        case .configurationError, .networkError, .timeout, .resourceUnavailable, .cancelled:
            Section {
                Text(candidate?.nutritionErrorMessage ?? "영양정보 서버에 연결하지 못했어요.")
                Button("다시 검색") {
                    coordinator.searchNutrition(candidateID: candidateID, searchTerm: searchTerm)
                }
            }
        case .manual:
            Section { Text("직접 입력한 영양정보를 사용합니다.") }
        case .idle, .none:
            Section {
                Button("영양정보 검색") {
                    coordinator.searchNutrition(candidateID: candidateID, searchTerm: searchTerm)
                }
            }
        }
    }

    @ViewBuilder
    private var matchRows: some View {
        if let matches = candidate?.nutritionMatches {
            ForEach(matches) { match in
                matchRow(match, selectable: match.basis.unit == candidate?.portion.unit)
            }
        }
    }

    private func matchRow(_ match: NutritionMatchCandidate, selectable: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(match.foodName).font(.headline)
                Spacer()
                Text("\(match.nutritionPerBasis.energyKcal, format: .number.precision(.fractionLength(0))) kcal")
                    .font(.subheadline.bold())
            }
            Text([match.category, match.makerName.isEmpty ? match.sourceName : match.makerName]
                .filter { !$0.isEmpty }.joined(separator: " · "))
                .font(.caption).foregroundStyle(.secondary)
            Text("\(match.basis.displayText)당 탄 \(grams(match.nutritionPerBasis.carbohydrateGrams)) · 단 \(grams(match.nutritionPerBasis.proteinGrams)) · 지 \(grams(match.nutritionPerBasis.fatGrams))")
                .font(.caption)
            if !match.reasons.isEmpty {
                Text(match.recommendationReason.isEmpty
                     ? match.reasons.map(\.displayName).joined(separator: " · ")
                     : match.recommendationReason)
                    .font(.caption2).foregroundStyle(.secondary)
            }
            if selectable {
                Button("이 영양정보 선택") {
                    if coordinator.selectNutrition(candidateID: candidateID, match: match) { dismiss() }
                }
                .buttonStyle(.borderedProminent)
            } else if match.basis.unit != candidate?.portion.unit {
                Text("단위 불일치").font(.caption.bold()).foregroundStyle(.orange)
            }
        }
        .padding(.vertical, 4)
    }

    private var candidate: FoodCandidate? {
        coordinator.candidates.first { $0.id == candidateID }
    }

    private var missingModifiers: [String] {
        coordinator.nutritionMissingModifiers(candidateID: candidateID)
    }

    private var canSearchCoreFood: Bool {
        guard let candidate else { return false }
        let query = NutritionSearchQuery(
            name: candidate.name,
            searchTerms: candidate.searchTerms,
            category: candidate.category,
            preparation: candidate.preparation,
            majorIngredients: candidate.majorIngredients,
            portion: candidate.portion
        )
        return NutritionNormalizer().intent(for: query).genericFallbackTerm != nil
    }

    private var portionText: String {
        let portion = candidate?.portion ?? originalCandidate.portion
        return "\(portion.estimatedAmount.formatted(.number.precision(.fractionLength(0...1))))\(portion.unit.symbol)"
    }

    private func grams(_ value: Double) -> String {
        "\(value.formatted(.number.precision(.fractionLength(0...1))))g"
    }
}
