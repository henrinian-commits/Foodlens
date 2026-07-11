import SwiftUI

struct OnboardingView: View {
    @State private var model: OnboardingViewModel
    @State private var showsSkipConfirmation = false
    @FocusState private var isKeyboardFocused: Bool

    init(repository: SwiftDataRepository?) {
        _model = State(initialValue: OnboardingViewModel(repository: repository))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: DesignTokens.Spacing.large) {
                    header
                    stepContent
                }
                .padding(.horizontal, DesignTokens.Spacing.standard)
                .padding(.bottom, DesignTokens.Spacing.xLarge)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Color(uiColor: .systemGroupedBackground))
            .safeAreaInset(edge: .bottom) { navigationBar }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("건너뛰기") { showsSkipConfirmation = true }
                        .accessibilityHint("프로필과 영양 목표 없이 오늘 화면으로 이동합니다")
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("완료") { isKeyboardFocused = false }
                }
            }
            .alert("온보딩을 건너뛸까요?", isPresented: $showsSkipConfirmation) {
                Button("계속 입력", role: .cancel) {}
                Button("건너뛰기") { model.skipOnboarding() }
            } message: {
                Text("프로필과 권장 목표는 생성되지 않아요. 나중에 설정에서 입력할 수 있습니다.")
            }
        }
        .tint(DesignTokens.Color.accent)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.medium) {
            ProgressView(value: model.progress)
                .tint(DesignTokens.Color.accent)
                .accessibilityLabel("온보딩 진행률")
                .accessibilityValue("\(model.step.rawValue + 1)단계, 전체 \(OnboardingViewModel.Step.allCases.count)단계")
            Text(model.step.title)
                .font(.system(.largeTitle, design: .rounded, weight: .bold))
                .accessibilityAddTraits(.isHeader)
        }
        .padding(.top, DesignTokens.Spacing.small)
    }

    @ViewBuilder
    private var stepContent: some View {
        switch model.step {
        case .welcome:
            welcomeStep
        case .basics:
            basicsStep
        case .goals:
            goalsStep
        case .optionalDetails:
            optionalStep
        case .summary:
            summaryStep
        }
    }

    private var welcomeStep: some View {
        VStack(spacing: DesignTokens.Spacing.large) {
            Image(systemName: "camera.metering.multispot")
                .font(.system(size: 64, weight: .medium))
                .foregroundStyle(DesignTokens.Color.accent)
                .accessibilityHidden(true)
            Text("사진으로 식사를 이해하고\n하루 영양을 간편하게 기록해요")
                .font(.title2.bold())
                .multilineTextAlignment(.center)
            Text("몇 가지 정보를 입력하면 일반적인 계산식으로 하루 참고 목표를 제안합니다. 입력 내용과 식단 기록은 기본적으로 이 기기에 저장됩니다.")
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            AppCard {
                Label {
                    Text("계산 결과는 건강관리 참고값이며 의료 진단이나 치료 조언이 아닙니다.")
                        .font(.subheadline)
                } icon: {
                    Image(systemName: "heart.text.square")
                        .foregroundStyle(DesignTokens.Color.accent)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, DesignTokens.Spacing.large)
    }

    private var basicsStep: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.standard) {
            Text("기초대사량 계산에 필요한 정보예요.")
                .foregroundStyle(.secondary)

            AppCard {
                VStack(alignment: .leading, spacing: DesignTokens.Spacing.medium) {
                    fieldTitle("계산 기준", required: true)
                    HStack(spacing: DesignTokens.Spacing.small) {
                        basisButton(.female)
                        basisButton(.male)
                    }
                    fieldError(.calculationBasis)
                }
            }

            AppCard {
                VStack(spacing: DesignTokens.Spacing.standard) {
                    numberField("출생연도", text: binding(\.birthYearText), suffix: "년", field: .birthYear, keyboard: .numberPad)
                    Divider()
                    numberField("키", text: binding(\.heightText), suffix: "cm", field: .height)
                    Divider()
                    numberField("현재 체중", text: binding(\.weightText), suffix: "kg", field: .weight)
                }
            }
        }
    }

    private var goalsStep: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.standard) {
            Text("평소 생활에 가장 가까운 항목을 선택하세요.")
                .foregroundStyle(.secondary)

            AppCard {
                VStack(alignment: .leading, spacing: DesignTokens.Spacing.small) {
                    fieldTitle("활동 수준", required: true)
                    ForEach(ActivityLevel.allCases, id: \.self) { level in
                        selectionRow(
                            title: level.displayName,
                            detail: level.detail,
                            selected: model.activityLevel == level
                        ) { model.activityLevel = level }
                    }
                }
            }

            AppCard {
                VStack(alignment: .leading, spacing: DesignTokens.Spacing.small) {
                    fieldTitle("관리 목표", required: true)
                    ForEach(ManagementGoal.allCases, id: \.self) { goal in
                        selectionRow(title: goal.displayName, selected: model.managementGoal == goal) {
                            model.managementGoal = goal
                        }
                    }
                }
            }

            AppCard {
                VStack(alignment: .leading, spacing: DesignTokens.Spacing.medium) {
                    fieldTitle("목표 강도", required: true)
                    Picker("목표 강도", selection: binding(\.goalIntensity)) {
                        ForEach(GoalIntensity.allCases, id: \.self) { intensity in
                            Text(intensity.displayName).tag(intensity)
                        }
                    }
                    .pickerStyle(.segmented)
                }
            }
        }
    }

    private var optionalStep: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.standard) {
            Text("모두 선택 사항입니다. 모르는 값은 비워 두세요.")
                .foregroundStyle(.secondary)

            AppCard {
                VStack(spacing: DesignTokens.Spacing.standard) {
                    numberField("체지방률", text: binding(\.bodyFatText), suffix: "%", field: .bodyFatPercentage)
                    Text("유효한 체지방률을 입력하면 제지방량 기반 Katch-McArdle 공식을 사용합니다.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Divider()
                    numberField("골격근량 또는 근육량", text: binding(\.skeletalMuscleMassText), suffix: "kg", field: .skeletalMuscleMass)
                    Divider()
                    numberField("목표 체중", text: binding(\.targetWeightText), suffix: "kg", field: .targetWeight)
                }
            }

            AppCard {
                VStack(spacing: DesignTokens.Spacing.standard) {
                    numberField("주당 운동 횟수", text: binding(\.weeklyExerciseCountText), suffix: "회", field: .weeklyExerciseCount, keyboard: .numberPad)
                    Divider()
                    numberField("주당 운동 시간", text: binding(\.weeklyExerciseMinutesText), suffix: "분", field: .weeklyExerciseMinutes, keyboard: .numberPad)
                }
            }

            AppCard {
                VStack(alignment: .leading, spacing: DesignTokens.Spacing.standard) {
                    fieldTitle("식사 성향")
                    Picker("식사 성향", selection: binding(\.dietaryPreference)) {
                        ForEach(DietaryPreference.allCases, id: \.self) { preference in
                            Text(preference.displayName).tag(preference)
                        }
                    }
                    .pickerStyle(.segmented)
                    textField("알레르기", text: binding(\.allergiesText), prompt: "예: 땅콩, 우유")
                    textField("피하고 싶은 음식", text: binding(\.avoidedFoodsText), prompt: "예: 가지, 매운 음식")
                    Text("여러 항목은 쉼표로 구분하세요.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var summaryStep: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.standard) {
            if let result = model.calculation {
                AppCard {
                    VStack(alignment: .leading, spacing: DesignTokens.Spacing.medium) {
                        Text("하루 권장 참고 목표")
                            .font(.headline)
                        HStack(alignment: .firstTextBaseline, spacing: DesignTokens.Spacing.small) {
                            Text(result.target.energyKcal, format: .number.precision(.fractionLength(0)))
                                .font(.system(.largeTitle, design: .rounded, weight: .bold))
                                .foregroundStyle(DesignTokens.Color.accent)
                            Text("kcal")
                                .foregroundStyle(.secondary)
                        }
                        Divider()
                        summaryRow("탄수화물", value: result.target.carbohydrateGrams, unit: "g", tint: DesignTokens.Color.carbohydrate)
                        summaryRow("단백질", value: result.target.proteinGrams, unit: "g", tint: DesignTokens.Color.protein)
                        summaryRow("지방", value: result.target.fatGrams, unit: "g", tint: DesignTokens.Color.fat)
                    }
                }

                AppCard {
                    VStack(alignment: .leading, spacing: DesignTokens.Spacing.small) {
                        Text("계산 기준")
                            .font(.headline)
                        detailRow("사용 공식", value: result.formula == .katchMcArdle ? "Katch-McArdle" : "Mifflin-St Jeor")
                        detailRow("기초대사량 추정", value: "\(Int(result.basalMetabolicRateKcal.rounded())) kcal")
                        detailRow("활동계수", value: result.activityMultiplier.formatted(.number.precision(.fractionLength(2...3))))
                        detailRow("일일 소비량 추정", value: "\(Int(result.totalDailyEnergyExpenditureKcal.rounded())) kcal")
                    }
                }
            }

            AppCard {
                Text("체성분, 활동량, 음식 섭취량은 실제와 다를 수 있어요. 목표는 일반적인 공식에 따른 참고값이며 의료 조언이 아닙니다.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var navigationBar: some View {
        VStack(spacing: DesignTokens.Spacing.small) {
            if let message = model.saveErrorMessage {
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.center)
                    .accessibilityLabel("오류: \(message)")
            }
            HStack(spacing: DesignTokens.Spacing.medium) {
                if model.canMoveBack {
                    Button("이전") { model.moveBack() }
                        .buttonStyle(.bordered)
                        .controlSize(.large)
                }
                Button(model.primaryButtonTitle) {
                    isKeyboardFocused = false
                    model.performPrimaryAction()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .frame(maxWidth: .infinity)
            }
        }
        .padding(.horizontal, DesignTokens.Spacing.standard)
        .padding(.vertical, DesignTokens.Spacing.medium)
        .background(.bar)
    }

    private func basisButton(_ basis: CalculationBasis) -> some View {
        Button {
            model.calculationBasis = basis
        } label: {
            HStack {
                Text(basis.displayName)
                Spacer(minLength: DesignTokens.Spacing.xSmall)
                if model.calculationBasis == basis {
                    Image(systemName: "checkmark.circle.fill")
                        .accessibilityHidden(true)
                }
            }
            .font(.body.weight(.semibold))
            .padding(DesignTokens.Spacing.medium)
            .frame(maxWidth: .infinity)
            .background(model.calculationBasis == basis ? DesignTokens.Color.accent.opacity(0.14) : Color(uiColor: .tertiarySystemFill))
            .foregroundStyle(model.calculationBasis == basis ? DesignTokens.Color.accent : .primary)
            .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Radius.control, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityValue(model.calculationBasis == basis ? "선택됨" : "선택 안 됨")
    }

    private func selectionRow(
        title: String,
        detail: String? = nil,
        selected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: DesignTokens.Spacing.medium) {
                VStack(alignment: .leading, spacing: DesignTokens.Spacing.xSmall) {
                    Text(title)
                        .foregroundStyle(.primary)
                    if let detail {
                        Text(detail)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(selected ? DesignTokens.Color.accent : .secondary)
                    .accessibilityHidden(true)
            }
            .padding(.vertical, DesignTokens.Spacing.small)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(selected ? "선택됨" : "선택 안 됨")
    }

    private func numberField(
        _ title: String,
        text: Binding<String>,
        suffix: String,
        field: ProfileField,
        keyboard: UIKeyboardType = .decimalPad
    ) -> some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.small) {
            fieldTitle(title, required: [.birthYear, .height, .weight].contains(field))
            HStack {
                TextField("입력", text: text)
                    .keyboardType(keyboard)
                    .focused($isKeyboardFocused)
                    .multilineTextAlignment(.trailing)
                    .accessibilityLabel(title)
                Text(suffix)
                    .foregroundStyle(.secondary)
            }
            .padding(DesignTokens.Spacing.medium)
            .background(Color(uiColor: .tertiarySystemFill))
            .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Radius.control, style: .continuous))
            fieldError(field)
        }
    }

    private func textField(_ title: String, text: Binding<String>, prompt: String) -> some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.small) {
            fieldTitle(title)
            TextField(prompt, text: text)
                .textInputAutocapitalization(.never)
                .focused($isKeyboardFocused)
                .padding(DesignTokens.Spacing.medium)
                .background(Color(uiColor: .tertiarySystemFill))
                .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Radius.control, style: .continuous))
        }
    }

    private func fieldTitle(_ title: String, required: Bool = false) -> some View {
        HStack(spacing: DesignTokens.Spacing.xSmall) {
            Text(title).font(.subheadline.weight(.semibold))
            if required {
                Text("필수")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(DesignTokens.Color.accent)
            }
        }
    }

    @ViewBuilder
    private func fieldError(_ field: ProfileField) -> some View {
        if let message = model.message(for: field) {
            Text(message)
                .font(.caption)
                .foregroundStyle(.red)
                .accessibilityLabel("입력 오류: \(message)")
        }
    }

    private func summaryRow(_ name: String, value: Double, unit: String, tint: Color) -> some View {
        HStack {
            Circle().fill(tint).frame(width: 10, height: 10).accessibilityHidden(true)
            Text(name)
            Spacer()
            Text("\(Int(value.rounded())) \(unit)").fontWeight(.semibold)
        }
        .accessibilityElement(children: .combine)
    }

    private func detailRow(_ name: String, value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(name).foregroundStyle(.secondary)
            Spacer()
            Text(value).fontWeight(.semibold)
        }
        .font(.subheadline)
        .accessibilityElement(children: .combine)
    }

    private func binding<Value>(_ keyPath: ReferenceWritableKeyPath<OnboardingViewModel, Value>) -> Binding<Value> {
        Binding(get: { model[keyPath: keyPath] }, set: { model[keyPath: keyPath] = $0 })
    }
}

struct OnboardingView_Previews: PreviewProvider {
    static var previews: some View {
        Group {
            OnboardingView(repository: nil)
                .preferredColorScheme(.light)
                .previewDisplayName("Welcome")

            OnboardingView(repository: nil)
                .preferredColorScheme(.dark)
                .dynamicTypeSize(.accessibility1)
                .previewDisplayName("Dark, Large Text")
        }
        .modelContainer(PreviewData.emptyContainer)
    }
}
