import XCTest
@testable import FoodLens

final class StubNutritionProviderRaceTests: XCTestCase {
    func testCancellationBeforeRegistrationLeavesNoWaiterAcrossOneHundredRuns() async {
        for _ in 0..<100 {
            let provider = StubNutritionProvider(defaultBehavior: .suspended(.empty))
            let request = makeRequest()
            let task = Task { try await provider.search(request) }
            task.cancel()
            _ = await task.result
            let snapshot = await provider.snapshot()
            XCTAssertEqual(snapshot.active, 0)
            XCTAssertEqual(snapshot.waiters, 0)
        }
    }

    func testCancellationAfterRegistrationLeavesNoWaiterAcrossOneHundredRuns() async {
        for _ in 0..<100 {
            let provider = StubNutritionProvider(defaultBehavior: .suspended(.empty))
            let request = makeRequest()
            let task = Task { try await provider.search(request) }
            let registered = await NutritionPipelineV2TestSupport.waitUntil {
                await provider.snapshot().waiters == 1
            }
            XCTAssertTrue(registered)
            task.cancel()
            _ = await task.result
            let snapshot = await provider.snapshot()
            XCTAssertEqual(snapshot.active, 0)
            XCTAssertEqual(snapshot.waiters, 0)
        }
    }

    func testCompletionCancellationRaceNeverDoubleResumesAcrossOneHundredRuns() async {
        for _ in 0..<100 {
            let provider = StubNutritionProvider(defaultBehavior: .suspended(.empty))
            let request = makeRequest()
            let task = Task { try await provider.search(request) }
            let registered = await NutritionPipelineV2TestSupport.waitUntil {
                await provider.snapshot().waiters == 1
            }
            XCTAssertTrue(registered)
            let release = Task { await provider.releaseAll() }
            task.cancel()
            _ = await task.result
            await release.value
            let snapshot = await provider.snapshot()
            XCTAssertEqual(snapshot.active, 0)
            XCTAssertEqual(snapshot.waiters, 0)
        }
    }

    private func makeRequest() -> NutritionResolutionRequest {
        NutritionResolutionRequest(
            candidate: NutritionPipelineV2TestSupport.candidate("race test"),
            generationID: UUID(),
            runID: UUID(),
            revision: 0
        )
    }
}
