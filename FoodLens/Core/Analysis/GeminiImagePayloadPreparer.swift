import Foundation
import ImageIO
import UniformTypeIdentifiers

struct GeminiImagePayloadPreparer: Sendable {
    let profile: GeminiModelProfile

    init(profile: GeminiModelProfile = GeminiConfiguration.defaultProfile) {
        self.profile = profile
    }

    func prepare(_ image: PreparedImage) async throws -> PreparedImage {
        try await Task.detached(priority: .userInitiated) {
            try Self.process(image, profile: profile)
        }.value
    }

    static func base64EncodedByteCount(for rawByteCount: Int) -> Int {
        ((rawByteCount + 2) / 3) * 4
    }

    private static func process(_ image: PreparedImage, profile: GeminiModelProfile) throws -> PreparedImage {
        try Task.checkCancellation()
        guard image.mimeType == "image/jpeg", !image.jpegData.isEmpty else {
            throw GeminiAnalysisError.imageTooLarge
        }

        let longestEdge = max(image.pixelWidth, image.pixelHeight)
        if longestEdge <= profile.maximumImageLongEdge,
           image.jpegData.count <= profile.targetImageByteRange.upperBound {
            return image
        }

        guard let source = CGImageSourceCreateWithData(image.jpegData as CFData, nil),
              CGImageSourceGetCount(source) > 0 else {
            throw GeminiAnalysisError.imageTooLarge
        }

        let edgeSteps = [1_024, 896, 768, 640, 512, 384]
        let qualitySteps: [Double] = [0.82, 0.74, 0.66, 0.58, 0.50, 0.42, 0.34]
        var smallestResult: PreparedImage?

        for edge in edgeSteps where edge <= profile.maximumImageLongEdge {
            try Task.checkCancellation()
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: edge,
                kCGImageSourceShouldCacheImmediately: true
            ]
            guard let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
                continue
            }

            for quality in qualitySteps {
                try Task.checkCancellation()
                let data = try encode(thumbnail, quality: quality)
                let prepared = PreparedImage(
                    jpegData: data,
                    pixelWidth: thumbnail.width,
                    pixelHeight: thumbnail.height,
                    byteCount: data.count,
                    mimeType: "image/jpeg",
                    preprocessingVersion: "\(image.preprocessingVersion)-gemini-\(profile.rawValue)",
                    originalPixelWidth: image.originalPixelWidth,
                    originalPixelHeight: image.originalPixelHeight
                )
                if let currentSmallest = smallestResult {
                    if data.count < currentSmallest.jpegData.count {
                        smallestResult = prepared
                    }
                } else {
                    smallestResult = prepared
                }
                if data.count <= profile.targetImageByteRange.upperBound {
                    return prepared
                }
            }
        }

        guard let smallestResult,
              smallestResult.jpegData.count <= profile.maximumImageByteCount else {
            throw GeminiAnalysisError.imageTooLarge
        }
        return smallestResult
    }

    private static func encode(_ image: CGImage, quality: Double) throws -> Data {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            data,
            UTType.jpeg.identifier as CFString,
            1,
            nil
        ) else {
            throw GeminiAnalysisError.imageTooLarge
        }
        CGImageDestinationAddImage(
            destination,
            image,
            [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary
        )
        guard CGImageDestinationFinalize(destination) else {
            throw GeminiAnalysisError.imageTooLarge
        }
        return data as Data
    }
}
