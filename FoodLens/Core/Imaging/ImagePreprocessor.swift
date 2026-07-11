import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

protocol ImagePreparing {
    func prepare(_ sourceData: Data) async throws -> PreparedImage
    func cancel() async
}

actor ImagePreprocessor: ImagePreparing {
    static let preprocessingVersion = "1"
    static let maximumLongEdge = 1_600
    static let targetByteCount = 2_000_000

    private var activeTask: Task<PreparedImage, Error>?

    func prepare(_ sourceData: Data) async throws -> PreparedImage {
        guard activeTask == nil else {
            throw ImagePreprocessingError.alreadyProcessing
        }

        let task = Task.detached(priority: .userInitiated) {
            try Task.checkCancellation()
            let image = try Self.process(sourceData)
            try Task.checkCancellation()
            return image
        }
        activeTask = task
        defer { activeTask = nil }

        do {
            return try await task.value
        } catch is CancellationError {
            task.cancel()
            throw ImagePreprocessingError.cancelled
        }
    }

    func cancel() {
        activeTask?.cancel()
    }

    nonisolated static func process(_ sourceData: Data) throws -> PreparedImage {
        try Task.checkCancellation()
        guard !sourceData.isEmpty,
              let source = CGImageSourceCreateWithData(sourceData as CFData, nil),
              CGImageSourceGetCount(source) > 0,
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let sourceWidth = number(properties[kCGImagePropertyPixelWidth]),
              let sourceHeight = number(properties[kCGImagePropertyPixelHeight]),
              sourceWidth > 0,
              sourceHeight > 0 else {
            throw ImagePreprocessingError.invalidImageData
        }

        let thumbnailOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maximumLongEdge,
            kCGImageSourceShouldCacheImmediately: true
        ]
        guard let normalizedImage = CGImageSourceCreateThumbnailAtIndex(
            source,
            0,
            thumbnailOptions as CFDictionary
        ) else {
            throw ImagePreprocessingError.invalidImageData
        }

        try Task.checkCancellation()
        let jpegData = try encodeJPEG(normalizedImage)
        return PreparedImage(
            jpegData: jpegData,
            pixelWidth: normalizedImage.width,
            pixelHeight: normalizedImage.height,
            byteCount: jpegData.count,
            mimeType: "image/jpeg",
            preprocessingVersion: preprocessingVersion,
            originalPixelWidth: sourceWidth,
            originalPixelHeight: sourceHeight
        )
    }

    private nonisolated static func encodeJPEG(_ image: CGImage) throws -> Data {
        let qualitySteps: [CGFloat] = [0.86, 0.78, 0.70, 0.62, 0.55]
        var smallestData: Data?

        for quality in qualitySteps {
            try Task.checkCancellation()
            let data = NSMutableData()
            guard let destination = CGImageDestinationCreateWithData(
                data,
                UTType.jpeg.identifier as CFString,
                1,
                nil
            ) else {
                throw ImagePreprocessingError.encodingFailed
            }

            let properties: [CFString: Any] = [
                kCGImageDestinationLossyCompressionQuality: quality
            ]
            CGImageDestinationAddImage(destination, image, properties as CFDictionary)
            guard CGImageDestinationFinalize(destination) else {
                throw ImagePreprocessingError.encodingFailed
            }

            let encoded = data as Data
            smallestData = encoded
            if encoded.count <= targetByteCount {
                return encoded
            }
        }

        guard let smallestData else {
            throw ImagePreprocessingError.encodingFailed
        }
        return smallestData
    }

    private nonisolated static func number(_ value: Any?) -> Int? {
        (value as? NSNumber)?.intValue
    }
}
