import AVFoundation
import UIKit
import XCTest
@testable import FoodLens

@MainActor
final class CaptureFlowTests: XCTestCase {
    func testPhotoSelectionCancellationEndsLoadingWithoutCreatingImage() {
        let model = CaptureFlowModel()

        model.beginPhotoLoading()
        model.photoSelectionCancelled()

        XCTAssertFalse(model.isLoadingPhoto)
        XCTAssertNil(model.sourceData)
        XCTAssertEqual(model.route, .sourceChoice)
    }

    func testPermissionPresentationBranches() {
        XCTAssertEqual(
            CameraAccessPresentation.resolve(authorizationStatus: .authorized, isCameraAvailable: true),
            .ready
        )
        XCTAssertEqual(
            CameraAccessPresentation.resolve(authorizationStatus: .notDetermined, isCameraAvailable: true),
            .requesting
        )
        XCTAssertEqual(
            CameraAccessPresentation.resolve(authorizationStatus: .denied, isCameraAvailable: true),
            .denied
        )
        XCTAssertEqual(
            CameraAccessPresentation.resolve(authorizationStatus: .restricted, isCameraAvailable: true),
            .restricted
        )
        XCTAssertEqual(
            CameraAccessPresentation.resolve(authorizationStatus: .authorized, isCameraAvailable: false),
            .unavailable
        )
    }

    func testSimulatorReportsCameraUnavailable() {
#if targetEnvironment(simulator)
        XCTAssertFalse(CameraSessionController.isBackCameraAvailable)
#endif
    }

    func testCancelFlowClearsTemporaryImageAndState() throws {
        let model = CaptureFlowModel()
        let data = try XCTUnwrap(makeImageData())
        model.receivePhotoData(data, source: .photoLibrary)

        model.cancelFlow()

        XCTAssertNil(model.sourceData)
        XCTAssertNil(model.preparedImage)
        XCTAssertNil(model.source)
        XCTAssertEqual(model.preparationState, .idle)
        XCTAssertEqual(model.route, .sourceChoice)
    }

    func testDuplicatePreparationRequestIsIgnoredByFlow() throws {
        let model = CaptureFlowModel()
        model.receivePhotoData(try XCTUnwrap(makeImageData()), source: .photoLibrary)

        model.prepareImage()
        model.prepareImage()

        XCTAssertEqual(model.preparationState, .preparing)
    }

    func testPreparationShowsProcessingStateAndBlocksDuplicateInput() async throws {
        let preprocessor = TestImagePreprocessor(result: .suspend)
        let model = CaptureFlowModel(preprocessor: preprocessor)
        model.receivePhotoData(try XCTUnwrap(makeImageData()), source: .photoLibrary)

        model.prepareImage()
        model.prepareImage()

        let reachedProcessing = await waitForState(model) { $0 == .processing }
        let callCount = await preprocessor.currentCallCount()
        XCTAssertTrue(reachedProcessing)
        XCTAssertEqual(callCount, 1)
        model.cancelFlow()
    }

    func testPreparationCompletionDisplaysPreparedImageState() async throws {
        let prepared = try XCTUnwrap(makePreparedImage())
        let model = CaptureFlowModel(preprocessor: TestImagePreprocessor(result: .success(prepared)))
        model.receivePhotoData(try XCTUnwrap(makeImageData()), source: .photoLibrary)

        model.prepareImage()

        let reachedReady = await waitForState(model) { $0 == .ready(prepared) }
        XCTAssertTrue(reachedReady)
        XCTAssertEqual(model.displayData, prepared.jpegData)
    }

    func testPreparationFailureDisplaysFailureState() async throws {
        let model = CaptureFlowModel(preprocessor: TestImagePreprocessor(result: .failure))
        model.receivePhotoData(try XCTUnwrap(makeImageData()), source: .photoLibrary)

        model.prepareImage()

        let reachedFailure = await waitForState(model) {
            if case .failed = $0 { return true }
            return false
        }
        XCTAssertTrue(reachedFailure)
    }

    func testSourceChoiceRendersOneSetOfTwoActions() {
        XCTAssertEqual(CaptureSourceOption.allCases, [.camera, .photoLibrary])
        XCTAssertEqual(Set(CaptureSourceOption.allCases.map(\.id)).count, 2)
    }

    func testGuidancePreferencePersistsDoNotShowAgain() throws {
        let suiteName = "CaptureGuidancePreferenceTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let preference = CaptureGuidancePreference(defaults: defaults)

        XCTAssertTrue(preference.shouldShowGuidance)
        preference.hideGuidance()
        XCTAssertFalse(CaptureGuidancePreference(defaults: defaults).shouldShowGuidance)
    }

    private func makeImageData() -> Data? {
        UIGraphicsImageRenderer(size: CGSize(width: 16, height: 12)).jpegData(withCompressionQuality: 0.8) { context in
            UIColor.systemGreen.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 16, height: 12))
        }
    }

    private func makePreparedImage() -> PreparedImage? {
        guard let data = makeImageData() else { return nil }
        return PreparedImage(
            jpegData: data,
            pixelWidth: 16,
            pixelHeight: 12,
            byteCount: data.count,
            mimeType: "image/jpeg",
            preprocessingVersion: "test",
            originalPixelWidth: 16,
            originalPixelHeight: 12
        )
    }

    private func waitForState(
        _ model: CaptureFlowModel,
        matching predicate: (ImagePreparationState) -> Bool
    ) async -> Bool {
        for _ in 0..<100 {
            if predicate(model.preparationState) { return true }
            try? await Task.sleep(nanoseconds: 1_000_000)
        }
        return false
    }
}

private actor TestImagePreprocessor: ImagePreparing {
    enum Result {
        case success(PreparedImage)
        case failure
        case suspend
    }

    private(set) var callCount = 0
    private let result: Result

    init(result: Result) {
        self.result = result
    }

    func prepare(_ sourceData: Data) async throws -> PreparedImage {
        callCount += 1
        switch result {
        case .success(let image): return image
        case .failure: throw ImagePreprocessingError.encodingFailed
        case .suspend:
            try await Task.sleep(nanoseconds: 10_000_000_000)
            throw CancellationError()
        }
    }

    func cancel() async {}

    func currentCallCount() -> Int {
        callCount
    }
}
