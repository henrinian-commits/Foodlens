import PhotosUI
import SwiftUI

struct CaptureFlowView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StateObject private var model = CaptureFlowModel()
    @StateObject private var cameraController = CameraSessionController()
    @State private var showsSourceDialog = true
    @State private var showsPhotoPicker = false
    @State private var showsGuidance = false
    @State private var pickerItem: PhotosPickerItem?

    private let guidancePreference = CaptureGuidancePreference()

    var body: some View {
        Group {
            switch model.route {
            case .sourceChoice:
                sourceChoiceView
            case .camera:
                cameraView
            case .review:
                reviewView
            }
        }
        .confirmationDialog(
            "음식 사진 가져오기",
            isPresented: $showsSourceDialog,
            titleVisibility: .visible
        ) {
            Button("카메라로 촬영") { chooseCamera() }
            Button("사진 보관함에서 선택") { showsPhotoPicker = true }
            Button("취소", role: .cancel) { cancelAndDismiss() }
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
                showsSourceDialog = true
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

                VStack(spacing: DesignTokens.Spacing.medium) {
                    Button("카메라로 촬영", action: chooseCamera)
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                    Button("사진 보관함에서 선택") { showsPhotoPicker = true }
                        .buttonStyle(.bordered)
                        .controlSize(.large)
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
            showsSourceDialog = true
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
                } else if model.preparationState == .processing {
                    ZStack {
                        Color.black.opacity(0.2).ignoresSafeArea()
                        ProgressView("사진 전처리 중")
                            .padding(DesignTokens.Spacing.large)
                            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: DesignTokens.Radius.control))
                    }
                    .transition(reduceMotion ? .identity : .opacity)
                }
            }
        }
    }

    private var reviewControls: some View {
        VStack(spacing: DesignTokens.Spacing.medium) {
            preparationStatus

            HStack(spacing: DesignTokens.Spacing.medium) {
                Button("다시 선택") {
                    pickerItem = nil
                    showsPhotoPicker = true
                }
                .buttonStyle(.bordered)
                .controlSize(.large)

                if model.source == .camera {
                    Button("재촬영") { model.showCamera() }
                        .buttonStyle(.bordered)
                        .controlSize(.large)
                }

                Spacer()

                if model.preparedImage == nil {
                    Button(model.preparationState.isFailure ? "다시 시도" : "사진 사용") {
                        model.prepareImage()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(model.preparationState == .processing)
                } else {
                    Button("완료", action: cancelAndDismiss)
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                }
            }
        }
        .padding(DesignTokens.Spacing.standard)
        .background(.bar)
    }

    @ViewBuilder
    private var preparationStatus: some View {
        switch model.preparationState {
        case .idle:
            EmptyView()
        case .processing:
            Label("전처리 중", systemImage: "hourglass")
                .font(.footnote)
                .foregroundStyle(.secondary)
        case .failed(let message):
            Label(message, systemImage: "exclamationmark.triangle.fill")
                .font(.footnote)
                .foregroundStyle(.red)
                .frame(maxWidth: .infinity, alignment: .leading)
        case .ready(let image):
            HStack {
                Label("전처리 완료", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(DesignTokens.Color.accent)
                Spacer()
                Text("\(image.pixelWidth)×\(image.pixelHeight) · \(image.byteCount.formatted(.byteCount(style: .file)))")
                    .foregroundStyle(.secondary)
            }
            .font(.footnote)
            .accessibilityElement(children: .combine)
        }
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

private extension ImagePreparationState {
    var isFailure: Bool {
        if case .failed = self { return true }
        return false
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
