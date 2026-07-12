import SwiftUI

struct AnalysisFlowView: View {
    @State private var coordinator: AnalysisCoordinator
    let existingMeals: [MealEntry]
    let onChooseAnotherPhoto: () -> Void
    let onFinish: () -> Void

    init(image: PreparedImage, analyzer: any FoodImageAnalyzer = MockFoodImageAnalyzer(),
         repository: SwiftDataRepository?, existingMeals: [MealEntry],
         onChooseAnotherPhoto: @escaping () -> Void, onFinish: @escaping () -> Void) {
        _coordinator = State(initialValue: AnalysisCoordinator(image: image, analyzer: analyzer, repository: repository))
        self.existingMeals = existingMeals
        self.onChooseAnotherPhoto = onChooseAnotherPhoto
        self.onFinish = onFinish
    }

    var body: some View {
        Group {
            switch coordinator.state {
            case .preparing, .analyzing:
                AnalysisProgressView(isPreparing: coordinator.state == .preparing) { coordinator.cancel(); onFinish() }
            case .ready, .partial:
                AnalysisResultView(coordinator: coordinator, existingMeals: existingMeals, onFinish: onFinish)
            case .failed(let message):
                failureView(message)
            case .cancelled:
                Color.clear.onAppear(perform: onFinish)
            }
        }
        .task { if coordinator.state == .preparing { coordinator.start() } }
    }

    private func failureView(_ message: String) -> some View {
        NavigationStack {
            VStack(spacing: DesignTokens.Spacing.large) {
                StatusView(content: .init(symbol: "exclamationmark.triangle.fill", title: "분석 실패", message: message))
                Button("다시 시도", action: coordinator.retry).buttonStyle(.borderedProminent).controlSize(.large)
                Button("다른 사진 선택", action: onChooseAnotherPhoto).buttonStyle(.bordered).controlSize(.large)
                Button("음식 직접 추가", action: coordinator.beginManualEntry).buttonStyle(.bordered).controlSize(.large)
                Button("취소") { coordinator.cancel(); onFinish() }.controlSize(.large)
            }.padding(DesignTokens.Spacing.large).navigationTitle("음식 분석")
        }
    }
}

private let analysisPreviewImage = PreparedImage(
    jpegData: Data(), pixelWidth: 1200, pixelHeight: 900, byteCount: 0,
    mimeType: "image/jpeg", preprocessingVersion: "preview",
    originalPixelWidth: 1200, originalPixelHeight: 900
)

#Preview("Normal") {
    AnalysisFlowView(image: analysisPreviewImage, analyzer: MockFoodImageAnalyzer(delayNanoseconds: 0),
        repository: nil, existingMeals: [], onChooseAnotherPhoto: {}, onFinish: {})
}

#Preview("Empty") {
    AnalysisFlowView(image: analysisPreviewImage, analyzer: MockFoodImageAnalyzer(scenario: .unable, delayNanoseconds: 0),
        repository: nil, existingMeals: [], onChooseAnotherPhoto: {}, onFinish: {})
}

#Preview("Partial") {
    AnalysisFlowView(image: analysisPreviewImage, analyzer: MockFoodImageAnalyzer(scenario: .partialSuccess, delayNanoseconds: 0),
        repository: nil, existingMeals: [], onChooseAnotherPhoto: {}, onFinish: {})
}

#Preview("Failure") {
    AnalysisFlowView(image: analysisPreviewImage, analyzer: MockFoodImageAnalyzer(scenario: .error, delayNanoseconds: 0),
        repository: nil, existingMeals: [], onChooseAnotherPhoto: {}, onFinish: {})
}

struct AnalysisProgressView: View {
    let isPreparing: Bool
    let onCancel: () -> Void
    var body: some View {
        NavigationStack {
            VStack(spacing: DesignTokens.Spacing.large) {
                ProgressView().controlSize(.large)
                Text(isPreparing ? "분석 준비" : "음식 후보를 찾고 있어요").font(.headline)
                Text("사진 속 음식을 구분하고 추정값을 준비합니다.").foregroundStyle(.secondary).multilineTextAlignment(.center)
            }.padding().frame(maxWidth: .infinity, maxHeight: .infinity)
                .navigationTitle("음식 분석").toolbar { Button("취소", action: onCancel) }
        }
    }
}
