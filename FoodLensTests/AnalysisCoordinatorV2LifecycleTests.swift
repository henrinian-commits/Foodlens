import XCTest
@testable import FoodLens

@MainActor
final class AnalysisCoordinatorV2LifecycleTests: XCTestCase {
    func testLocalResultAppearsBeforeUnresolvedRemoteBatchFinishes() async throws {
        let banana = NutritionPipelineV2TestSupport.candidate("바나나", amount: 500)
        let remote = NutritionPipelineV2TestSupport.candidate("느린 원격 음식")
        let provider = StubNutritionProvider(defaultBehavior: .nonCooperative(.empty))
        let coordinator = AnalysisCoordinator(
            image: preparedImage,
            analyzer: LifecycleMultiAnalyzer(candidates: [banana, remote]),
            repository: nil,
            nutritionPipeline: NutritionPipelineV2(
                catalog: try LocalNutritionCatalog.bundled(),
                remoteProvider: provider,
                clock: StubNutritionPipelineClock()
            )
        )
        coordinator.start()
        let remoteStarted = await NutritionPipelineV2TestSupport.waitUntil {
            await provider.snapshot().active == 1
        }
        XCTAssertTrue(remoteStarted)

        XCTAssertEqual(
            coordinator.candidates.first(where: { $0.id == banana.id })?.nutritionState,
            .automaticMatch
        )
        XCTAssertEqual(
            coordinator.candidates.first(where: { $0.id == remote.id })?.nutritionState,
            .searching
        )
        XCTAssertGreaterThan(coordinator.total.energyKcal, 0)
        await coordinator.cancelNutritionResolution()
        await provider.releaseAll()
    }

    func testAccurateReanalysisRejectsPreviousGenerationResult() async throws {
        let oldCandidate = NutritionPipelineV2TestSupport.candidate("이전 원격 음식")
        let newCandidate = NutritionPipelineV2TestSupport.candidate("바나나", amount: 500)
        let provider = StubNutritionProvider(defaultBehavior: .nonCooperative(.init(matches: [
            .init(
                candidate: NutritionPipelineV2TestSupport.match("이전 원격 음식"),
                kind: .exact
            )
        ])))
        let pipeline = NutritionPipelineV2(
            catalog: try LocalNutritionCatalog.bundled(),
            remoteProvider: provider,
            clock: StubNutritionPipelineClock()
        )
        let coordinator = AnalysisCoordinator(
            image: preparedImage,
            analyzers: FoodImageAnalyzerSet(
                fast: LifecycleAnalyzer(candidate: oldCandidate),
                accurate: LifecycleAnalyzer(candidate: newCandidate)
            ),
            repository: nil,
            nutritionPipeline: pipeline
        )
        coordinator.start()
        let oldStarted = await NutritionPipelineV2TestSupport.waitUntil {
            await provider.snapshot().active == 1
        }
        XCTAssertTrue(oldStarted)
        let oldGeneration = coordinator.nutritionGenerationID

        coordinator.analyzeAccurately()
        let newResolved = await NutritionPipelineV2TestSupport.waitUntil {
            coordinator.candidates.first?.name == "바나나"
                && coordinator.candidates.first?.nutritionState == .automaticMatch
        }
        XCTAssertTrue(newResolved)
        XCTAssertNotEqual(coordinator.nutritionGenerationID, oldGeneration)
        XCTAssertEqual(coordinator.candidates.first?.nutritionSource, .seed)
        XCTAssertEqual(coordinator.nutritionResolvingCount, 0)

        await provider.releaseAll()
        await Task.yield()
        XCTAssertEqual(coordinator.candidates.first?.name, "바나나")
        XCTAssertEqual(coordinator.candidates.first?.nutritionSource, .seed)
    }

    func testPreviousCancellationCleanupCannotClearNewGeneration() async throws {
        let oldCandidate = NutritionPipelineV2TestSupport.candidate("취소 A")
        let provider = StubNutritionProvider(defaultBehavior: .nonCooperative(.empty))
        let pipeline = NutritionPipelineV2(
            catalog: try LocalNutritionCatalog.bundled(),
            remoteProvider: provider,
            clock: StubNutritionPipelineClock()
        )
        let coordinator = AnalysisCoordinator(
            image: preparedImage,
            analyzer: LifecycleAnalyzer(candidate: oldCandidate),
            repository: nil,
            nutritionPipeline: pipeline
        )
        coordinator.start()
        let oldStarted = await NutritionPipelineV2TestSupport.waitUntil {
            await provider.snapshot().active == 1
        }
        XCTAssertTrue(oldStarted)

        let generationToCancel = coordinator.nutritionGenerationID
        let cancellation = Task {
            await coordinator.cancelNutritionResolution(generationID: generationToCancel)
        }
        await Task.yield()
        coordinator.candidates = [NutritionPipelineV2TestSupport.candidate("바나나")]
        coordinator.startNutritionResolution()
        await coordinator.waitForNutritionResolution()
        await cancellation.value

        XCTAssertEqual(coordinator.candidates.first?.name, "바나나")
        XCTAssertEqual(coordinator.candidates.first?.nutritionState, .automaticMatch)
        XCTAssertEqual(coordinator.nutritionResolvingCount, 0)
        await provider.releaseAll()
    }

    private var preparedImage: PreparedImage {
        PreparedImage(
            jpegData: Data([0xFF, 0xD8, 0xFF, 0xD9]),
            pixelWidth: 10,
            pixelHeight: 10,
            byteCount: 4,
            mimeType: "image/jpeg",
            preprocessingVersion: "test",
            originalPixelWidth: 10,
            originalPixelHeight: 10
        )
    }
}

private struct LifecycleAnalyzer: FoodImageAnalyzer {
    let candidate: FoodCandidate

    func analyze(_ image: PreparedImage) async throws -> FoodAnalysisResult {
        FoodAnalysisResult(candidates: [candidate])
    }
}

private struct LifecycleMultiAnalyzer: FoodImageAnalyzer {
    let candidates: [FoodCandidate]

    func analyze(_ image: PreparedImage) async throws -> FoodAnalysisResult {
        FoodAnalysisResult(candidates: candidates)
    }
}
