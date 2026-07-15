import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import FoodLens

final class ImagePreprocessorTests: XCTestCase {
    func testLongEdgeIsLimitedAndAspectRatioIsPreserved() throws {
        let source = try makeJPEG(width: 3_200, height: 1_600)
        let result = try ImagePreprocessor.process(source)

        XCTAssertLessThanOrEqual(max(result.pixelWidth, result.pixelHeight), 1_024)
        XCTAssertEqual(result.pixelWidth, 1_024)
        XCTAssertEqual(result.pixelHeight, 512)
    }

    func testProducesJPEGWithExpectedContract() throws {
        let result = try ImagePreprocessor.process(makeJPEG(width: 800, height: 600))

        XCTAssertEqual(result.jpegData.prefix(2), Data([0xFF, 0xD8]))
        XCTAssertEqual(result.byteCount, result.jpegData.count)
        XCTAssertEqual(result.mimeType, "image/jpeg")
        XCTAssertEqual(result.preprocessingVersion, "2")
    }

    func testCompressionTargetsEightHundredKilobytesAndEnforcesHardLimit() throws {
        let source = try makeNoisyJPEG(width: 2_400, height: 2_400)
        let result = try ImagePreprocessor.process(source)

        XCTAssertLessThanOrEqual(result.byteCount, ImagePreprocessor.targetByteCount)
        XCTAssertLessThanOrEqual(result.byteCount, ImagePreprocessor.maximumByteCount)
        XCTAssertLessThanOrEqual(max(result.pixelWidth, result.pixelHeight), 1_024)
    }

    func testSmallImageIsNotUpscaled() throws {
        let result = try ImagePreprocessor.process(makeJPEG(width: 32, height: 24))

        XCTAssertEqual(result.pixelWidth, 32)
        XCTAssertEqual(result.pixelHeight, 24)
    }

    func testInvalidImageDataIsRejected() {
        XCTAssertThrowsError(try ImagePreprocessor.process(Data("not an image".utf8))) { error in
            XCTAssertEqual(error as? ImagePreprocessingError, .invalidImageData)
        }
    }

    func testOrientationIsBakedIntoPixels() throws {
        let source = try makeJPEG(width: 80, height: 40, orientation: 6)
        let result = try ImagePreprocessor.process(source)

        XCTAssertEqual(result.pixelWidth, 40)
        XCTAssertEqual(result.pixelHeight, 80)
        XCTAssertTrue(outputOrientation(result.jpegData) == nil || outputOrientation(result.jpegData) == 1)
    }

    func testOutputRemovesLocationAndExifMetadata() throws {
        let source = try makeJPEG(width: 100, height: 60, includesMetadata: true)
        let result = try ImagePreprocessor.process(source)
        let properties = try XCTUnwrap(imageProperties(result.jpegData))

        XCTAssertNil(properties[kCGImagePropertyGPSDictionary])
        let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any]
        XCTAssertNil(exif?[kCGImagePropertyExifUserComment])
        XCTAssertNil(properties[kCGImagePropertyTIFFDictionary])
    }

    func testConcurrentRequestIsRejected() async throws {
        let source = try makeNoisyJPEG(width: 2_400, height: 2_400)
        let preprocessor = ImagePreprocessor()
        let first = Task { try await preprocessor.prepare(source) }
        await Task.yield()

        do {
            _ = try await preprocessor.prepare(source)
            XCTFail("Second request should be rejected")
        } catch {
            XCTAssertEqual(error as? ImagePreprocessingError, .alreadyProcessing)
        }
        _ = try await first.value
    }

    private func makeJPEG(
        width: Int,
        height: Int,
        orientation: Int = 1,
        includesMetadata: Bool = false
    ) throws -> Data {
        let colorSpace = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        let context = try XCTUnwrap(CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.setFillColor(CGColor(red: 0.22, green: 0.58, blue: 0.31, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return try encode(try XCTUnwrap(context.makeImage()), orientation: orientation, includesMetadata: includesMetadata)
    }

    private func makeNoisyJPEG(width: Int, height: Int) throws -> Data {
        let bytesPerRow = width * 4
        var pixels = Data(count: bytesPerRow * height)
        pixels.withUnsafeMutableBytes { rawBuffer in
            guard let bytes = rawBuffer.bindMemory(to: UInt8.self).baseAddress else { return }
            var value: UInt32 = 0x1234_5678
            for index in 0..<(width * height) {
                value = 1_664_525 &* value &+ 1_013_904_223
                let offset = index * 4
                bytes[offset] = UInt8(truncatingIfNeeded: value)
                bytes[offset + 1] = UInt8(truncatingIfNeeded: value >> 8)
                bytes[offset + 2] = UInt8(truncatingIfNeeded: value >> 16)
                bytes[offset + 3] = 255
            }
        }
        let provider = try XCTUnwrap(CGDataProvider(data: pixels as CFData))
        let colorSpace = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        let image = try XCTUnwrap(CGImage(
            width: width,
            height: height,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: bytesPerRow,
            space: colorSpace,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: provider,
            decode: nil,
            shouldInterpolate: false,
            intent: .defaultIntent
        ))
        return try encode(image, orientation: 1, includesMetadata: false, quality: 1)
    }

    private func encode(
        _ image: CGImage,
        orientation: Int,
        includesMetadata: Bool,
        quality: CGFloat = 0.9
    ) throws -> Data {
        let data = NSMutableData()
        let destination = try XCTUnwrap(CGImageDestinationCreateWithData(
            data,
            UTType.jpeg.identifier as CFString,
            1,
            nil
        ))
        var properties: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: quality,
            kCGImagePropertyOrientation: orientation
        ]
        if includesMetadata {
            properties[kCGImagePropertyGPSDictionary] = [kCGImagePropertyGPSLatitude: 37.5]
            properties[kCGImagePropertyExifDictionary] = [kCGImagePropertyExifUserComment: "private"]
            properties[kCGImagePropertyTIFFDictionary] = [kCGImagePropertyTIFFMake: "FoodLens Test"]
        }
        CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        return data as Data
    }

    private func imageProperties(_ data: Data) -> [CFString: Any]? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
    }

    private func outputOrientation(_ data: Data) -> Int? {
        (imageProperties(data)?[kCGImagePropertyOrientation] as? NSNumber)?.intValue
    }
}
