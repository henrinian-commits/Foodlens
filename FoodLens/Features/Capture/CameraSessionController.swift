import AVFoundation
import Foundation
import UIKit

enum CameraAccessPresentation: Equatable {
    case requesting
    case ready
    case denied
    case restricted
    case unavailable

    static func resolve(
        authorizationStatus: AVAuthorizationStatus,
        isCameraAvailable: Bool
    ) -> CameraAccessPresentation {
        guard isCameraAvailable else { return .unavailable }
        switch authorizationStatus {
        case .authorized: return .ready
        case .notDetermined: return .requesting
        case .denied: return .denied
        case .restricted: return .restricted
        @unknown default: return .denied
        }
    }
}

enum CameraSessionError: LocalizedError {
    case unavailable
    case configurationFailed
    case captureFailed

    var errorDescription: String? {
        switch self {
        case .unavailable:
            return "이 기기에서는 카메라를 사용할 수 없어요."
        case .configurationFailed:
            return "카메라를 시작하지 못했어요."
        case .captureFailed:
            return "사진을 촬영하지 못했어요. 다시 시도해 주세요."
        }
    }
}

final class CameraSessionController: NSObject, ObservableObject, @unchecked Sendable {
    let session = AVCaptureSession()

    @Published private(set) var accessPresentation: CameraAccessPresentation = .requesting
    @Published private(set) var isRunning = false
    @Published private(set) var isCapturing = false
    @Published private(set) var errorMessage: String?

    private let photoOutput = AVCapturePhotoOutput()
    private let sessionQueue = DispatchQueue(label: "com.foodlens.camera-session", qos: .userInitiated)
    private var isConfigured = false
    private var captureHandler: ((Result<Data, Error>) -> Void)?

    func prepare(captureHandler: @escaping (Result<Data, Error>) -> Void) {
        self.captureHandler = captureHandler
        let available = Self.isBackCameraAvailable
        let status = AVCaptureDevice.authorizationStatus(for: .video)
        accessPresentation = .resolve(authorizationStatus: status, isCameraAvailable: available)

        guard available else { return }
        switch status {
        case .authorized:
            startSession()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.accessPresentation = granted ? .ready : .denied
                    if granted { self.startSession() }
                }
            }
        case .denied, .restricted:
            break
        @unknown default:
            accessPresentation = .denied
        }
    }

    func startIfAuthorized() {
        guard AVCaptureDevice.authorizationStatus(for: .video) == .authorized,
              Self.isBackCameraAvailable else { return }
        accessPresentation = .ready
        startSession()
    }

    func capturePhoto() {
        guard accessPresentation == .ready, isRunning, !isCapturing else { return }
        isCapturing = true

        sessionQueue.async { [weak self] in
            guard let self else { return }
            let settings = AVCapturePhotoSettings()
            settings.photoQualityPrioritization = .quality
            if let connection = self.photoOutput.connection(with: .video),
               connection.isVideoRotationAngleSupported(Self.captureRotationAngle) {
                connection.videoRotationAngle = Self.captureRotationAngle
            }
            self.photoOutput.capturePhoto(with: settings, delegate: self)
        }
    }

    func stopSession() {
        sessionQueue.async { [weak self] in
            guard let self else { return }
            if self.session.isRunning {
                self.session.stopRunning()
            }
            DispatchQueue.main.async { self.isRunning = false }
        }
    }

    func shutdown() {
        captureHandler = nil
        isCapturing = false
        stopSession()
    }

    func clearError() {
        errorMessage = nil
    }

    private func startSession() {
        sessionQueue.async { [weak self] in
            guard let self else { return }
            do {
                if !self.isConfigured {
                    try self.configureSession()
                    self.isConfigured = true
                }
                guard !self.session.isRunning else { return }
                self.session.startRunning()
                DispatchQueue.main.async { self.isRunning = true }
            } catch {
                DispatchQueue.main.async {
                    self.errorMessage = CameraSessionError.configurationFailed.localizedDescription
                }
            }
        }
    }

    private func configureSession() throws {
        guard let camera = AVCaptureDevice.default(
            .builtInWideAngleCamera,
            for: .video,
            position: .back
        ) else {
            throw CameraSessionError.unavailable
        }

        session.beginConfiguration()
        defer { session.commitConfiguration() }
        session.sessionPreset = .photo

        let input = try AVCaptureDeviceInput(device: camera)
        guard session.canAddInput(input), session.canAddOutput(photoOutput) else {
            throw CameraSessionError.configurationFailed
        }
        session.addInput(input)
        session.addOutput(photoOutput)
        photoOutput.maxPhotoQualityPrioritization = .quality
    }

    private func finishCapture(_ result: Result<Data, Error>) {
        isCapturing = false
        if case .failure(let error) = result {
            errorMessage = error.localizedDescription
        }
        captureHandler?(result)
    }

    static var isBackCameraAvailable: Bool {
#if targetEnvironment(simulator)
        false
#else
        AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) != nil
#endif
    }

    private static var captureRotationAngle: CGFloat {
        switch UIDevice.current.orientation {
        case .landscapeLeft: return 0
        case .landscapeRight: return 180
        case .portraitUpsideDown: return 270
        default: return 90
        }
    }
}

extension CameraSessionController: AVCapturePhotoCaptureDelegate {
    nonisolated func photoOutput(
        _ output: AVCapturePhotoOutput,
        didFinishProcessingPhoto photo: AVCapturePhoto,
        error: Error?
    ) {
        let result: Result<Data, Error>
        if let error {
            result = .failure(error)
        } else if let data = photo.fileDataRepresentation() {
            result = .success(data)
        } else {
            result = .failure(CameraSessionError.captureFailed)
        }

        DispatchQueue.main.async { [weak self] in
            self?.finishCapture(result)
        }
    }
}
