import XCTest
@testable import FoodLens

@MainActor
final class NutritionPipelineV2CatalogTests: XCTestCase {
    func testMissingCatalogFallsBackToRemoteWithoutThrowing() async throws {
        let match = NutritionPipelineV2TestSupport.match("원격 음식")
        let provider = StubNutritionProvider(defaultBehavior: .response(
            .init(matches: [.init(candidate: match, kind: .exact)])
        ))
        let pipeline = NutritionPipelineV2(
            catalogAvailability: LocalNutritionCatalogLoader.load(data: nil),
            remoteProvider: provider,
            clock: StubNutritionPipelineClock()
        )

        let output = await pipeline.resolve(
            candidates: [NutritionPipelineV2TestSupport.candidate("원격 음식")],
            generationID: UUID()
        )

        XCTAssertEqual(output.first?.state, .resolved)
        let providerSnapshot = await provider.snapshot()
        XCTAssertEqual(providerSnapshot.calls, 1)
    }

    func testMalformedCatalogBecomesUnavailable() {
        assertUnavailable(
            LocalNutritionCatalogLoader.load(data: Data("{".utf8)),
            expected: .malformedJSON
        )
    }

    func testCatalogSchemaMismatchBecomesUnavailable() {
        assertUnavailable(
            LocalNutritionCatalogLoader.load(data: document(schema: 2)),
            expected: .unsupportedSchema
        )
    }

    func testZeroBasisCatalogRecordBecomesUnavailable() {
        assertUnavailable(
            LocalNutritionCatalogLoader.load(data: document(basisAmount: 0)),
            expected: .invalidRecord("test-food")
        )
    }

    func testInvalidNutritionCatalogRecordBecomesUnavailable() {
        assertUnavailable(
            LocalNutritionCatalogLoader.load(data: document(kcal: -1)),
            expected: .invalidRecord("test-food")
        )
    }

    func testDuplicateCanonicalIDBecomesUnavailable() {
        assertUnavailable(
            LocalNutritionCatalogLoader.load(data: document(duplicate: true)),
            expected: .duplicateCanonicalID("test-food")
        )
    }

    func testUnavailableCatalogAndRemoteReturnConfigurationFinalState() async {
        let pipeline = NutritionPipelineV2(
            catalogAvailability: .unavailable(.missingResource),
            remoteProvider: nil,
            clock: StubNutritionPipelineClock()
        )
        let output = await pipeline.resolve(
            candidates: [NutritionPipelineV2TestSupport.candidate("설정 오류 음식")],
            generationID: UUID()
        )
        XCTAssertEqual(output.first?.state, .failed)
        XCTAssertEqual(output.first?.failure?.kind, .configuration)
        XCTAssertEqual(output.filter { !$0.state.isFinal }.count, 0)
    }

    func testLocalAndRemoteUseIdenticalCalculatorAndRounding() async throws {
        let food = NutritionPipelineV2TestSupport.candidate("테스트 음식", amount: 137)
        let localCatalog = try LocalNutritionCatalog(data: document())
        let localProvider = StubNutritionProvider()
        let local = NutritionPipelineV2(
            catalog: localCatalog,
            remoteProvider: localProvider,
            clock: StubNutritionPipelineClock()
        )
        let remoteMatch = NutritionPipelineV2TestSupport.match(
            "테스트 음식",
            id: "official-test",
            kcal: 123.4,
            carbohydrate: 21.2,
            protein: 9.3,
            fat: 4.4
        )
        let remoteProvider = StubNutritionProvider(defaultBehavior: .response(
            .init(matches: [.init(candidate: remoteMatch, kind: .exact)])
        ))
        let remote = NutritionPipelineV2(
            catalog: try LocalNutritionCatalog(data: emptyDocument()),
            remoteProvider: remoteProvider,
            clock: StubNutritionPipelineClock()
        )

        let localOutput = await local.resolve(candidates: [food], generationID: UUID())
        let remoteOutput = await remote.resolve(candidates: [food], generationID: UUID())

        XCTAssertEqual(localOutput.first?.calculatedNutrition, remoteOutput.first?.calculatedNutrition)
        XCTAssertEqual(localOutput.first?.nutrition, remoteOutput.first?.nutrition)
        XCTAssertEqual(localOutput.first?.nutrition.energyKcal, 169)
        XCTAssertEqual(localOutput.first?.nutrition.carbohydrateGrams, 29)
    }

    func testZeroPortionNeverResolvesOrCallsRemote() async throws {
        let provider = StubNutritionProvider()
        let pipeline = NutritionPipelineV2(
            catalog: try LocalNutritionCatalog(data: document()),
            remoteProvider: provider,
            clock: StubNutritionPipelineClock()
        )
        let output = await pipeline.resolve(
            candidates: [NutritionPipelineV2TestSupport.candidate("테스트 음식", amount: 0)],
            generationID: UUID()
        )
        XCTAssertEqual(output.first?.state, .failed)
        XCTAssertEqual(output.first?.failure?.kind, .invalidInput)
        let providerSnapshot = await provider.snapshot()
        XCTAssertEqual(providerSnapshot.calls, 0)
    }

    func testLocalUnitMismatchIsExplicit() async throws {
        let pipeline = NutritionPipelineV2(
            catalog: try LocalNutritionCatalog(data: document()),
            remoteProvider: StubNutritionProvider(),
            clock: StubNutritionPipelineClock()
        )
        let output = await pipeline.resolve(
            candidates: [NutritionPipelineV2TestSupport.candidate(
                "테스트 음식",
                unit: .milliliter
            )],
            generationID: UUID()
        )
        XCTAssertEqual(output.first?.state, .unitMismatch)
    }

    func testEveryCatalogFailureFallsBackThroughCoordinatorWhenRemoteExists() async {
        for (index, availability) in catalogFailures().enumerated() {
            let name = "카탈로그 fallback \(index)"
            let match = NutritionPipelineV2TestSupport.match(name)
            let provider = StubNutritionProvider(defaultBehavior: .response(
                .init(matches: [.init(candidate: match, kind: .exact)])
            ))
            let pipeline = NutritionPipelineV2(
                catalogAvailability: availability,
                remoteProvider: provider,
                clock: StubNutritionPipelineClock()
            )
            let coordinator = NutritionPipelineV2Coordinator(pipeline: pipeline)

            await coordinator.resolve(candidates: [NutritionPipelineV2TestSupport.candidate(name)])

            XCTAssertEqual(coordinator.resolutions.values.first?.state, .resolved)
            XCTAssertEqual(coordinator.resolvingCount, 0)
            let registrySnapshot = await pipeline.inFlightSnapshot()
            XCTAssertEqual(registrySnapshot, .init(entries: 0, waiters: 0))
        }
    }

    func testEveryCatalogFailureFinalizesConfigurationWhenRemoteIsUnavailable() async {
        for (index, availability) in catalogFailures().enumerated() {
            let pipeline = NutritionPipelineV2(
                catalogAvailability: availability,
                remoteProvider: nil,
                clock: StubNutritionPipelineClock()
            )
            let coordinator = NutritionPipelineV2Coordinator(pipeline: pipeline)

            await coordinator.resolve(candidates: [
                NutritionPipelineV2TestSupport.candidate("카탈로그 configuration \(index)")
            ])

            XCTAssertEqual(coordinator.resolutions.values.first?.failure?.kind, .configuration)
            XCTAssertEqual(coordinator.resolvingCount, 0)
            let registrySnapshot = await pipeline.inFlightSnapshot()
            XCTAssertEqual(registrySnapshot, .init(entries: 0, waiters: 0))
        }
    }

    private func assertUnavailable(
        _ availability: LocalNutritionCatalogAvailability,
        expected: LocalNutritionCatalog.LoadError
    ) {
        guard case .unavailable(let error) = availability else {
            return XCTFail("Expected unavailable catalog")
        }
        XCTAssertEqual(error, expected)
    }

    private func catalogFailures() -> [LocalNutritionCatalogAvailability] {
        [
            LocalNutritionCatalogLoader.load(data: nil),
            LocalNutritionCatalogLoader.load(data: Data("{".utf8)),
            LocalNutritionCatalogLoader.load(data: document(schema: 2)),
            LocalNutritionCatalogLoader.load(data: document(basisAmount: 0)),
            LocalNutritionCatalogLoader.load(data: document(duplicate: true))
        ]
    }

    private func emptyDocument() -> Data {
        Data(#"{"schemaVersion":1,"dataVersion":"test-v1","records":[]}"#.utf8)
    }

    private func document(
        schema: Int = 1,
        basisAmount: Double = 100,
        kcal: Double = 123.4,
        duplicate: Bool = false
    ) -> Data {
        let record = """
        {
          "canonicalID":"test-food","canonicalName":"테스트 음식","aliases":[],
          "cookingMethod":"raw","category":"테스트","basisAmount":\(basisAmount),
          "basisUnit":"gram","kcal":\(kcal),"carbohydrate":21.2,
          "protein":9.3,"fat":4.4,"sourceName":"공식 테스트",
          "sourceID":"official-test","dataVersion":"test-v1"
        }
        """
        let records = duplicate ? "[\(record),\(record)]" : "[\(record)]"
        return Data("""
        {"schemaVersion":\(schema),"dataVersion":"test-v1","records":\(records)}
        """.utf8)
    }
}
