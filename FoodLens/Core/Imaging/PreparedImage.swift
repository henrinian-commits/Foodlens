import Foundation

struct PreparedImage: Hashable, Sendable {
    let jpegData: Data
    let pixelWidth: Int
    let pixelHeight: Int
    let byteCount: Int
    let mimeType: String
    let preprocessingVersion: String
    let originalPixelWidth: Int
    let originalPixelHeight: Int
}

enum ImagePreprocessingError: LocalizedError, Equatable {
    case invalidImageData
    case encodingFailed
    case outputTooLarge
    case alreadyProcessing
    case cancelled

    var errorDescription: String? {
        switch self {
        case .invalidImageData:
            return "이미지를 읽을 수 없어요. 다른 사진을 선택해 주세요."
        case .encodingFailed:
            return "이미지를 준비하지 못했어요. 다시 시도해 주세요."
        case .outputTooLarge:
            return "사진 용량이 너무 커요. 다른 사진을 선택해 주세요."
        case .alreadyProcessing:
            return "이미지를 이미 준비하고 있어요."
        case .cancelled:
            return "이미지 준비가 취소되었어요."
        }
    }
}
