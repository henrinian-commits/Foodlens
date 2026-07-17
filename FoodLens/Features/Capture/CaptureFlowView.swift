import PhotosUI
import SwiftUI

enum CaptureSourceOption: String, CaseIterable, Identifiable {
    case camera
    case photoLibrary

    var id: String { rawValue }

    var title: String {
        switch self {
        case .camera: "카메라로 촬영"
        case .photoLibrary: "사진 보관함에서 선택"
        }
    }

    var systemImage: String {
        switch self {
        case .camera: "camera.fill"
        case .photoLibrary: "photo.on.rectangle"
        }
    }
}

struct CaptureFlowView: View {
    @Environment(\.dismiss) private var dismiss
    @StateObject private var model = CaptureFlowModel()
    @StateObject private var cameraController = CameraSessionController()
    @State private var showsPhotoPicker = false
    @State private var showsGuidance = false
    @State private var pickerItem: PhotosPickerItem?
    @State private var analysisImage: PreparedImage?

    let repository: SwiftDataRepository?
    let existingMeals: [MealEntry]
    let analyzers: FoodImageAnalyzerSet
    let nutritionRepository: any NutritionRepository

    private let guidancePreference = CaptureGuidancePreference()

    init(
        analyzers: FoodImageAnalyzerSet = .mock,
        nutritionRepository: any NutritionRepository = CompositeNutritionRepository(remote: nil),
        repository: SwiftDataRepository? = nil,
        existingMeals: [MealEntry] = []
    ) {
        self.analyzers = analyzers
        self.nutritionRepository = nutritionRepository
        self.repository = repository
        self.existingMeals = existingMeals
    }

    var body: some View {
        Group {
            if let analysisImage {
                AnalysisFlowView(
                    image: analysisImage,
                    analyzers: analyzers,
                    nutritionRepository: nutritionRepository,
                    repository: repository,
                    existingMeals: existingMeals
                ) {
                    self.analysisImage = nil
                    model.returnToSourceChoice()
                    showsPhotoPicker = true
                } onFinish: {
                    cancelAndDismiss()
                }
            } else {
                switch model.route {
                case .sourceChoice: sourceChoiceView
                case .camera: cameraView
                case .review: reviewView
                }
            }
        }
        .photosPicker(
            isPresented: $showsPhotoPicker,
            selection: $pickerItem,
            matching: .images,
            preferredItemEncoding: .automatic
        )
        .sheet(isPresented: $showsGuidance) {
            CaptureGuidanceView { hideForFuture in
                if hideForFuture { guidancePreference.hideGuidance() }
                showsGuidance = false
                model.showCamera()
            } onCancel: {
                showsGuidance = false
            }
            .presentationDetents([.medium, .large])
        }
        .onChange(of: pickerItem) { _, item in
            guard let item else { return }
            loadPhoto(item)
        }
        .onChange(of: showsPhotoPicker) { _, isPresented in
            if !isPresented, pickerItem == nil { model.photoSelectionCancelled() }
        }
        .alert("사진을 준비하지 못했어요", isPresented: errorAlert) {
            Button("확인", role: .cancel) { model.errorMessage = nil }
        } message: {
            Text(model.errorMessage ?? "다시 시도해 주세요.")
        }
        .onDisappear {
            cameraController.shutdown()
            model.cancelFlow()
        }
    }

    private var sourceChoiceView: some View {
        NavigationStack {
            VStack(spacing: DesignTokens.Spacing.large) {
                StatusView(
                    content: StatusContent(
                        symbol: "camera.viewfinder",
                        title: "음식 사진을 준비해 주세요",
                        message: "직접 촬영하거나 사진 보관함에서 한 장을 선택할 수 있어요."
                    )
                )

                AppCard {
                    VStack(spacing: DesignTokens.Spacing.medium) {
                        ForEach(CaptureSourceOption.allCases) { option in
                            sourceButton(option: option) {
                                chooseSource(option)
                            }
                        }
                    }
                }
            }
            .padding(DesignTokens.Spacing.large)
            .navigationTitle("음식 사진")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("취소", action: cancelAndDismiss)
                }
            }
            .overlay {
                if model.isLoadingPhoto {
                    ZStack {
                        Color.black.opacity(0.16).ignoresSafeArea()
                        ProgressView("사진 불러오는 중")
                            .padding(DesignTokens.Spacing.large)
                            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: DesignTokens.Radius.control))
                    }
                }
            }
        }
    }

    private var cameraView: some View {
        CameraView(controller: cameraController) {
            cameraController.shutdown()
            model.returnToSourceChoice()
        }
        .onAppear {
            cameraController.prepare { result in
                switch result {
                case .success(let data):
                    cameraController.stopSession()
                    model.receivePhotoData(data, source: .camera)
                case .failure(let error):
                    model.failPhotoLoading(error)
                }
            }
        }
    }

    private var reviewView: some View {
        Group {
            switch model.preparationState {
            case .idle:
                photoReviewView
            case .preparing, .processing:
                CapturePreparationProgressView(
                    isPreparing: model.preparationState == .preparing,
                    onCancel: cancelAndDismiss
                )
            case .ready(let image):
                CapturePreparationCompleteView(
                    image: image,
                    onAnalyze: { analysisImage = image },
                    onReselect: selectAnotherPhoto,
                    onCancel: cancelAndDismiss
                )
            case .failed(let message):
                CapturePreparationFailureView(
                    message: message,
                    onRetry: model.prepareImage,
                    onReselect: selectAnotherPhoto,
                    onCancel: cancelAndDismiss
                )
            }
        }
    }

    private var photoReviewView: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if let data = model.displayData, let image = UIImage(data: data) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Color.black)
                        .accessibilityLabel("선택한 음식 사진")
                }

                reviewControls
            }
            .background(Color(uiColor: .systemBackground))
            .navigationTitle("사진 확인")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("취소", action: cancelAndDismiss)
                }
            }
            .overlay {
                if model.isLoadingPhoto {
                    ZStack {
                        Color.black.opacity(0.2).ignoresSafeArea()
                        ProgressView("사진 불러오는 중")
                            .padding(DesignTokens.Spacing.large)
                            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: DesignTokens.Radius.control))
                    }
                }
            }
        }
    }

    private var reviewControls: some View {
        VStack(spacing: DesignTokens.Spacing.medium) {
            HStack(spacing: DesignTokens.Spacing.medium) {
                Button("다시 선택", action: selectAnotherPhoto)
                .buttonStyle(.bordered)
                .controlSize(.large)

                if model.source == .camera {
                    Button("재촬영") { model.showCamera() }
                        .buttonStyle(.bordered)
                        .controlSize(.large)
                }

                Spacer()

                Button("사진 사용") {
                    model.prepareImage()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            }
        }
        .padding(DesignTokens.Spacing.standard)
        .background(.bar)
        .disabled(model.isPreparingImage)
    }

    private var errorAlert: Binding<Bool> {
        Binding(get: { model.errorMessage != nil }, set: { if !$0 { model.errorMessage = nil } })
    }

    private func chooseCamera() {
        if guidancePreference.shouldShowGuidance {
            showsGuidance = true
        } else {
            model.showCamera()
        }
    }

    private func selectAnotherPhoto() {
        pickerItem = nil
        showsPhotoPicker = true
    }

    private func chooseSource(_ option: CaptureSourceOption) {
        switch option {
        case .camera: chooseCamera()
        case .photoLibrary: showsPhotoPicker = true
        }
    }

    private func sourceButton(option: CaptureSourceOption, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(option.title, systemImage: option.systemImage)
                .frame(maxWidth: .infinity, minHeight: 44)
        }
        .buttonStyle(.bordered)
        .accessibilityIdentifier("capture.source.\(option.rawValue)")
    }

    private func loadPhoto(_ item: PhotosPickerItem) {
        model.beginPhotoLoading()
        Task {
            do {
                let data = try await PhotoPickerLoader.loadData(from: item)
                model.receivePhotoData(data, source: .photoLibrary)
            } catch is CancellationError {
                model.photoSelectionCancelled()
            } catch {
                model.failPhotoLoading(error)
            }
            pickerItem = nil
        }
    }

    private func cancelAndDismiss() {
        cameraController.shutdown()
        model.cancelFlow()
        dismiss()
    }
}

struct CaptureFlowView_Previews: PreviewProvider {
    static var previews: some View {
        Group {
            CaptureFlowView().previewDisplayName("Source")
            CaptureGuidanceView(onContinue: { _ in }, onCancel: {})
                .preferredColorScheme(.dark)
                .previewDisplayName("Guidance Dark")
        }
    }
}
