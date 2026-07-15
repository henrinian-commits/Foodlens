import Foundation

enum CaptureSource: Equatable {
    case camera
    case photoLibrary
}

enum CaptureRoute: Equatable {
    case sourceChoice
    case camera
    case review
}

enum ImagePreparationState: Equatable {
    case idle
    case preparing
    case processing
    case ready(PreparedImage)
    case failed(String)
}

@MainActor
final class CaptureFlowModel: ObservableObject {
    @Published private(set) var route: CaptureRoute = .sourceChoice
    @Published private(set) var source: CaptureSource?
    @Published private(set) var sourceData: Data?
    @Published private(set) var preparationState: ImagePreparationState = .idle
    @Published private(set) var isLoadingPhoto = false
    @Published var errorMessage: String?

    private let preprocessor: any ImagePreparing
    private var preparationTask: Task<Void, Never>?
    private var requestID = UUID()

    init(preprocessor: any ImagePreparing = ImagePreprocessor()) {
        self.preprocessor = preprocessor
    }

    var displayData: Data? {
        if case .ready(let image) = preparationState { return image.jpegData }
        return sourceData
    }

    var preparedImage: PreparedImage? {
        guard case .ready(let image) = preparationState else { return nil }
        return image
    }

    var isPreparingImage: Bool {
        preparationState.isInProgress
    }

    func showCamera() {
        clearImage()
        route = .camera
    }

    func returnToSourceChoice() {
        clearImage()
        route = .sourceChoice
    }

    func beginPhotoLoading() {
        isLoadingPhoto = true
        errorMessage = nil
    }

    func receivePhotoData(_ data: Data, source: CaptureSource) {
        isLoadingPhoto = false
        guard !data.isEmpty else {
            errorMessage = ImagePreprocessingError.invalidImageData.localizedDescription
            return
        }
        clearImage()
        self.source = source
        sourceData = data
        route = .review
    }

    func failPhotoLoading(_ error: Error) {
        isLoadingPhoto = false
        errorMessage = error.localizedDescription
    }

    func photoSelectionCancelled() {
        isLoadingPhoto = false
    }

    func prepareImage() {
        guard !preparationState.isInProgress, let sourceData else { return }
        ImagePreparationDiagnostics.photoUseSelected()
        preparationState = .processing
        ImagePreparationDiagnostics.processingEntered()
        let currentRequestID = UUID()
        requestID = currentRequestID

        preparationTask = Task { [weak self] in
            guard let self else { return }
            do {
                await Task.yield()
                guard !Task.isCancelled, requestID == currentRequestID else { return }
                let prepared = try await preprocessor.prepare(sourceData)
                guard !Task.isCancelled, requestID == currentRequestID else { return }
                self.sourceData = nil
                preparationState = .ready(prepared)
            } catch {
                guard !Task.isCancelled, requestID == currentRequestID else { return }
                preparationState = .failed(error.localizedDescription)
            }
        }
    }

    func cancelFlow() {
        clearImage()
        route = .sourceChoice
        errorMessage = nil
        isLoadingPhoto = false
    }

    private func clearImage() {
        requestID = UUID()
        preparationTask?.cancel()
        preparationTask = nil
        Task { await preprocessor.cancel() }
        source = nil
        sourceData = nil
        preparationState = .idle
    }
}

private extension ImagePreparationState {
    var isInProgress: Bool {
        self == .preparing || self == .processing
    }
}
