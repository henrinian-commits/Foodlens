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

        XCTAssertEqual(model.preparationState, .processing)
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
}
