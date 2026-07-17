import XCTest
import UIKit
@testable import FoodLens

final class GeminiAnalyzerTests: XCTestCase {
    func testMultipleFoodsConvertToFoodCandidates() async throws {
        let foods = [
            GeminiTestFixture.food(index: 0),
            GeminiTestFixture.food(index: 1, name: "김치", searchTerms: ["배추김치"])
        ]
        let (analyzer, _) = try makeAnalyzer(payload: GeminiTestFixture.payload(foods: foods))
        let result = try await analyzer.analyze(GeminiTestFixture.preparedImage())

        XCTAssertEqual(result.candidates.map(\.name), ["흰밥", "김치"])
        XCTAssertEqual(result.candidates.first?.position?.width, 0.4)
    }

    func testSeedNutritionMatchesNameAndScalesByEstimatedAmount() async throws {
        let (analyzer, _) = try makeAnalyzer(payload: GeminiTestFixture.payload())
        let result = try await analyzer.analyze(GeminiTestFixture.preparedImage())
        let candidate = try XCTUnwrap(result.candidates.first)

        XCTAssertEqual(candidate.nutritionSource, .seed)
        XCTAssertEqual(candidate.nutrition.energyKcal, 296, accuracy: 0.001)
        XCTAssertFalse(candidate.requiresConfirmation)
    }

    func testUnmatchedFoodKeepsRecognitionAndAwaitsNutritionLookup() async throws {
        let food = GeminiTestFixture.food(name: "알 수 없는 음식", searchTerms: ["미확인 음식"])
        let (analyzer, _, logger) = try makeAnalyzerWithLogger(
            payload: GeminiTestFixture.payload(foods: [food])
        )
        let result = try await analyzer.analyze(GeminiTestFixture.preparedImage())
        let candidate = try XCTUnwrap(result.candidates.first)

        XCTAssertEqual(candidate.nutrition, .zero)
        XCTAssertEqual(candidate.nutritionSource, .manual)
        XCTAssertFalse(candidate.requiresConfirmation)
        XCTAssertEqual(candidate.nutritionState, .unresolved)
        XCTAssertTrue(result.isPartial)
        let event = await logger.snapshot().last
        XCTAssertEqual(event?.failureStage, .nutritionResolution)
        XCTAssertEqual(event?.seedMatchCount, 0)
        XCTAssertEqual(event?.seedMissCount, 1)
    }

    func testGeminiQuestionMarksMatchedCandidateForConfirmation() async throws {
        let food = GeminiTestFixture.food(questions: ["밥 양이 1공기인가요?"])
        let (analyzer, _) = try makeAnalyzer(payload: GeminiTestFixture.payload(foods: [food]))
        let result = try await analyzer.analyze(GeminiTestFixture.preparedImage())

        let candidate = try XCTUnwrap(result.candidates.first)
        XCTAssertFalse(candidate.needsFoodReview)
        XCTAssertTrue(candidate.needsPortionReview)
        XCTAssertTrue(result.warnings.contains { $0.message.contains("1공기") })
    }

    func testHighConfidenceConfirmationFlagDoesNotCreateFalseFoodWarning() async throws {
        let food = GeminiTestFixture.food(requiresConfirmation: true)
        let (analyzer, _) = try makeAnalyzer(payload: GeminiTestFixture.payload(foods: [food]))
        let result = try await analyzer.analyze(GeminiTestFixture.preparedImage())

        let candidate = try XCTUnwrap(result.candidates.first)
        XCTAssertFalse(candidate.needsFoodReview)
        XCTAssertFalse(candidate.needsPortionReview)
    }

    func testUnanalyzablePayloadMapsToDomainResult() async throws {
        let payload = GeminiTestFixture.payload(
            foods: [],
            isAnalyzable: false,
            failureReason: "too_blurry"
        )
        let (analyzer, _) = try makeAnalyzer(payload: payload)
        let result = try await analyzer.analyze(GeminiTestFixture.preparedImage())

        XCTAssertFalse(result.isAnalyzable)
        XCTAssertEqual(result.failureReason, .tooBlurry)
        XCTAssertTrue(result.candidates.isEmpty)
    }

    func testOneInvalidFoodOutOfThreeReturnsTwoAsPartialSuccess() async throws {
        let foods = [
            GeminiTestFixture.food(index: 0),
            GeminiTestFixture.food(index: 1, name: "잘못된 후보", unit: "oz"),
            GeminiTestFixture.food(index: 2, name: "김치", searchTerms: ["배추김치"])
        ]
        let (analyzer, _, logger) = try makeAnalyzerWithLogger(
            payload: GeminiTestFixture.payload(foods: foods)
        )

        let result = try await analyzer.analyze(GeminiTestFixture.preparedImage())

        XCTAssertEqual(result.candidates.map(\.name), ["흰밥", "김치"])
        XCTAssertTrue(result.isPartial)
        XCTAssertTrue(result.warnings.contains { $0.message.contains("제외") })
        let events = await logger.snapshot()
        let semanticEvent = events.last { $0.failureStage == .semanticValidation }
        XCTAssertEqual(semanticEvent?.acceptedCandidateCount, 2)
        XCTAssertEqual(semanticEvent?.rejectedCandidateCount, 1)
        XCTAssertEqual(semanticEvent?.semanticViolation, .invalidUnit)
    }

    func testFoodCountMismatchAndDuplicateIndexesDoNotFailAnalysis() async throws {
        let foods = [
            GeminiTestFixture.food(index: 0),
            GeminiTestFixture.food(index: 0, name: "김치", searchTerms: ["배추김치"])
        ]
        let (analyzer, _) = try makeAnalyzer(
            payload: GeminiTestFixture.payload(foods: foods, foodCount: 99)
        )

        let result = try await analyzer.analyze(GeminiTestFixture.preparedImage())

        XCTAssertEqual(result.candidates.count, 2)
    }

    func testInvalidBoundingBoxKeepsFoodWithoutPosition() async throws {
        let food = GeminiTestFixture.food(
            position: ["x": 9.0, "y": 9.0, "width": 1.0, "height": 1.0]
        )
        let (analyzer, _) = try makeAnalyzer(payload: GeminiTestFixture.payload(foods: [food]))

        let result = try await analyzer.analyze(GeminiTestFixture.preparedImage())

        XCTAssertEqual(result.candidates.count, 1)
        XCTAssertNil(result.candidates.first?.position)
    }

    func testAllInvalidFoodsFailOnlyWhenNoValidCandidateRemains() async throws {
        let foods = [
            GeminiTestFixture.food(index: 0, estimated: -1, minimum: -2, maximum: 1),
            GeminiTestFixture.food(index: 1, name: "", unit: "oz")
        ]
        let (analyzer, _) = try makeAnalyzer(payload: GeminiTestFixture.payload(foods: foods))

        do {
            _ = try await analyzer.analyze(GeminiTestFixture.preparedImage())
            XCTFail("Expected semantic validation failure")
        } catch {
            XCTAssertEqual(error as? GeminiAnalysisError, .semanticValidation(.invalidPortion))
        }
    }

    func testAnalyzableResponseWithNoFoodsMapsToEmptyCandidates() async throws {
        let (analyzer, _) = try makeAnalyzer(payload: GeminiTestFixture.payload(foods: []))

        do {
            _ = try await analyzer.analyze(GeminiTestFixture.preparedImage())
            XCTFail("Expected empty candidates")
        } catch {
            XCTAssertEqual(error as? GeminiAnalysisError, .emptyCandidates)
        }
    }

    func testInvalidImageOverOneMegabyteIsRejectedBeforeRequest() async throws {
        let (analyzer, transport) = try makeAnalyzer(payload: GeminiTestFixture.payload())
        let oversized = GeminiTestFixture.preparedImage(
            data: Data(repeating: 0xAA, count: GeminiModelProfile.fast.maximumImageByteCount + 1)
        )
        do {
            _ = try await analyzer.analyze(oversized)
            XCTFail("Expected imageTooLarge")
        } catch {
            XCTAssertEqual(error as? GeminiAnalysisError, .imageTooLarge)
        }
        let requestCount = await transport.requestCount()
        XCTAssertEqual(requestCount, 0)
    }

    func testActualJPEGDataCountControlsUploadLimit() async throws {
        let image = PreparedImage(
            jpegData: Data([0xFF, 0xD8, 0xFF, 0xD9]),
            pixelWidth: 10,
            pixelHeight: 10,
            byteCount: GeminiModelProfile.fast.maximumImageByteCount + 10,
            mimeType: "image/jpeg",
            preprocessingVersion: "test",
            originalPixelWidth: 10,
            originalPixelHeight: 10
        )
        let prepared = try await GeminiImagePayloadPreparer().prepare(image)
        XCTAssertEqual(prepared.jpegData.count, 4)
    }

    func testFastImageIsDownsampledTo1024AndOneMegabyteHardLimit() async throws {
        let source = generatedJPEG(width: 1_800, height: 1_200)
        let image = PreparedImage(
            jpegData: source,
            pixelWidth: 1_800,
            pixelHeight: 1_200,
            byteCount: source.count,
            mimeType: "image/jpeg",
            preprocessingVersion: "test",
            originalPixelWidth: 1_800,
            originalPixelHeight: 1_200
        )

        let result = try await GeminiImagePayloadPreparer(profile: .fast).prepare(image)

        XCTAssertLessThanOrEqual(max(result.pixelWidth, result.pixelHeight), 1_024)
        XCTAssertLessThanOrEqual(result.jpegData.count, 1_000_000)
        XCTAssertLessThanOrEqual(result.jpegData.count, GeminiModelProfile.fast.targetImageByteRange.upperBound)
        XCTAssertEqual(
            GeminiImagePayloadPreparer.base64EncodedByteCount(for: result.jpegData.count),
            result.jpegData.base64EncodedData().count
        )
    }

    func testFastAndAccurateReuseCaptureOptimizedImageWithoutReencoding() async throws {
        let captureImage = try ImagePreprocessor.process(generatedJPEG(width: 1_800, height: 1_200))

        let fastImage = try await GeminiImagePayloadPreparer(profile: .fast).prepare(captureImage)
        let accurateImage = try await GeminiImagePayloadPreparer(profile: .accurate).prepare(captureImage)

        XCTAssertEqual(fastImage, captureImage)
        XCTAssertEqual(accurateImage, captureImage)
    }

    @MainActor
    func testImagePreparationYieldsMainActorWhileDetachedWorkRuns() async throws {
        let source = generatedJPEG(width: 1_800, height: 1_200)
        let image = PreparedImage(
            jpegData: source, pixelWidth: 1_800, pixelHeight: 1_200, byteCount: source.count,
            mimeType: "image/jpeg", preprocessingVersion: "test",
            originalPixelWidth: 1_800, originalPixelHeight: 1_200
        )
        var mainActorAdvanced = false
        let preparation = Task { try await GeminiImagePayloadPreparer().prepare(image) }
        Task { @MainActor in mainActorAdvanced = true }

        await Task.yield()
        XCTAssertTrue(mainActorAdvanced)
        _ = try await preparation.value
    }

    private func makeAnalyzer(
        payload: [String: Any]
    ) throws -> (GeminiFoodImageAnalyzer, GeminiTransportStub) {
        let (analyzer, transport, _) = try makeAnalyzerWithLogger(payload: payload)
        return (analyzer, transport)
    }

    private func makeAnalyzerWithLogger(
        payload: [String: Any]
    ) throws -> (GeminiFoodImageAnalyzer, GeminiTransportStub, RecordingGeminiLogger) {
        let transport = GeminiTransportStub(steps: [.response(try GeminiTestFixture.envelope(payload: payload), 200)])
        let logger = RecordingGeminiLogger()
        let client = GeminiAPIClient(
            configuration: try GeminiTestFixture.configuration(),
            transport: transport,
            logger: logger,
            sleeper: RecordingGeminiSleeper()
        )
        return (GeminiFoodImageAnalyzer(client: client), transport, logger)
    }

    private func generatedJPEG(width: Int, height: Int) -> Data {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: width, height: height))
        let image = renderer.image { context in
            UIColor.systemBackground.setFill()
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            for row in 0..<24 {
                for column in 0..<36 {
                    UIColor(
                        hue: CGFloat((row * 36 + column) % 360) / 360,
                        saturation: 0.7,
                        brightness: 0.85,
                        alpha: 1
                    ).setFill()
                    context.fill(CGRect(
                        x: column * 50,
                        y: row * 50,
                        width: 50,
                        height: 50
                    ))
                }
            }
        }
        return image.jpegData(compressionQuality: 0.95)!
    }
}
