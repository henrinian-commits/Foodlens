import CoreGraphics
import Foundation
import ImageIO
import OSLog
import UniformTypeIdentifiers

protocol ImagePreparing: Sendable {
    func prepare(_ sourceData: Data) async throws -> PreparedImage
    func cancel() async
}

enum ImagePreparationDiagnostics {
    private static let logger = Logger(subsystem: "com.example.FoodLens", category: "ImagePreparation")

    static func photoUseSelected(at date: Date = Date()) {
#if DEBUG
        logger.debug("event=photo_use_selected time=\(date.timeIntervalSince1970, privacy: .public)")
#endif
    }

    static func processingEntered(at date: Date = Date()) {
#if DEBUG
        logger.debug("event=processing_entered time=\(date.timeIntervalSince1970, privacy: .public)")
#endif
    }

    static func preprocessingStarted(at date: Date) {
#if DEBUG
        logger.debug("event=preprocessing_started time=\(date.timeIntervalSince1970, privacy: .public)")
#endif
    }

    static func preprocessingFinished(startedAt: Date, endedAt: Date = Date(), byteCount: Int) {
#if DEBUG
        let durationMilliseconds = max(Int(endedAt.timeIntervalSince(startedAt) * 1_000), 0)
        logger.debug(
            "event=preprocessing_finished time=\(endedAt.timeIntervalSince1970, privacy: .public) duration_ms=\(durationMilliseconds) result_bytes=\(byteCount)"
        )
#endif
    }
}

actor ImagePreprocessor: ImagePreparing {
    static let preprocessingVersion = "2"
    static let maximumLongEdge = 1_024
    static let targetByteCount = 800_000
    static let maximumByteCount = 1_000_000

    private var activeTask: Task<PreparedImage, Error>?

    func prepare(_ sourceData: Data) async throws -> PreparedImage {
        guard activeTask == nil else {
            throw ImagePreprocessingError.alreadyProcessing
        }

        let task = Task.detached(priority: .userInitiated) {
            let startedAt = Date()
            ImagePreparationDiagnostics.preprocessingStarted(at: startedAt)
            do {
                try Task.checkCancellation()
                let image = try Self.process(sourceData)
                try Task.checkCancellation()
                ImagePreparationDiagnostics.preprocessingFinished(
                    startedAt: startedAt,
                    byteCount: image.byteCount
                )
                return image
            } catch {
                ImagePreparationDiagnostics.preprocessingFinished(startedAt: startedAt, byteCount: 0)
                throw error
            }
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

        let edgeSteps = [1_024, 896, 768, 640, 512, 384]
        var smallest: (image: CGImage, data: Data)?
        for edge in edgeSteps {
            try Task.checkCancellation()
            guard let normalizedImage = thumbnail(from: source, maximumEdge: edge) else { continue }
            let jpegData = try encodeJPEG(normalizedImage)
            if let currentSmallest = smallest {
                if jpegData.count < currentSmallest.data.count {
                    smallest = (normalizedImage, jpegData)
                }
            } else {
                smallest = (normalizedImage, jpegData)
            }
            if jpegData.count <= targetByteCount {
                return preparedImage(
                    image: normalizedImage,
                    data: jpegData,
                    sourceWidth: sourceWidth,
                    sourceHeight: sourceHeight
                )
            }
        }

        guard let smallest, smallest.data.count <= maximumByteCount else {
            throw ImagePreprocessingError.outputTooLarge
        }
        return preparedImage(
            image: smallest.image,
            data: smallest.data,
            sourceWidth: sourceWidth,
            sourceHeight: sourceHeight
        )
    }

    private nonisolated static func thumbnail(
        from source: CGImageSource,
        maximumEdge: Int
    ) -> CGImage? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maximumEdge,
            kCGImageSourceShouldCacheImmediately: true
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    private nonisolated static func preparedImage(
        image: CGImage,
        data: Data,
        sourceWidth: Int,
        sourceHeight: Int
    ) -> PreparedImage {
        return PreparedImage(
            jpegData: data,
            pixelWidth: image.width,
            pixelHeight: image.height,
            byteCount: data.count,
            mimeType: "image/jpeg",
            preprocessingVersion: preprocessingVersion,
            originalPixelWidth: sourceWidth,
            originalPixelHeight: sourceHeight
        )
    }

    private nonisolated static func encodeJPEG(_ image: CGImage) throws -> Data {
        let qualitySteps: [CGFloat] = [0.82, 0.74, 0.66, 0.58, 0.50, 0.42, 0.34]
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
