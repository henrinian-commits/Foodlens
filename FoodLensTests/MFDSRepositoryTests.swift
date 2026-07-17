import XCTest
@testable import FoodLens

final class MFDSRepositoryTests: XCTestCase {
    func testMFDSRepositoryBuildsOfficialRequestAndAutoMatches() async throws {
        let data = try NutritionTestFixture.response(items: [NutritionTestFixture.item()])
        let transport = MFDSTransportStub(steps: [.response(data, 200)])
        let repository = try makeRepository(transport: transport)

        let result = try await repository.search(NutritionTestFixture.query())

        XCTAssertEqual(result.disposition, .automatic)
        XCTAssertEqual(result.selected?.foodName, "비빔막국수")
        let capturedRequest = await transport.firstRequest()
        let request = try XCTUnwrap(capturedRequest)
        let names = Set(URLComponents(url: request.url!, resolvingAgainstBaseURL: false)!.queryItems!.map(\.name))
        XCTAssertEqual(names, ["serviceKey", "pageNo", "numOfRows", "type", "FOOD_NM_KR"])
        XCTAssertEqual(request.httpMethod, "GET")
    }

    func testSuccessfulSearchUsesMemoryCache() async throws {
        let data = try NutritionTestFixture.response(items: [NutritionTestFixture.item()])
        let transport = MFDSTransportStub(steps: [.response(data, 200)])
        let logger = RecordingMFDSLogger()
        let repository = try makeRepository(transport: transport, logger: logger)

        _ = try await repository.search(NutritionTestFixture.query())
        _ = try await repository.search(NutritionTestFixture.query())

        let requestCount = await transport.requestCount()
        let events = await logger.snapshot()
        XCTAssertEqual(requestCount, 1)
        XCTAssertEqual(events.last?.cacheHit, true)
    }

    func testEmptyResultIsReturnedWithoutFailure() async throws {
        let transport = MFDSTransportStub(steps: [
            .response(try NutritionTestFixture.response(items: []), 200),
            .response(try NutritionTestFixture.response(items: []), 200)
        ])
        let result = try await makeRepository(transport: transport).search(NutritionTestFixture.query())
        XCTAssertEqual(result.disposition, .notFound)
        XCTAssertTrue(result.candidates.isEmpty)
        XCTAssertEqual(result.source, .mfds)
    }

    func testServerErrorRetriesOnceThenSucceeds() async throws {
        let transport = MFDSTransportStub(steps: [
            .response(Data(), 503),
            .response(try NutritionTestFixture.response(items: [NutritionTestFixture.item()]), 200)
        ])
        let result = try await makeRepository(transport: transport).search(NutritionTestFixture.query())
        XCTAssertEqual(result.disposition, .automatic)
        let requestCount = await transport.requestCount()
        XCTAssertEqual(requestCount, 2)
    }

    func testAuthenticationAndDecodeErrorsDoNotRetry() async throws {
        let auth = MFDSTransportStub(steps: [.response(Data(), 403)])
        do {
            _ = try await makeRepository(transport: auth).search(NutritionTestFixture.query())
            XCTFail("Expected authentication error")
        } catch {
            XCTAssertEqual(error as? MFDSAnalysisError, .authentication)
        }
        let authRequestCount = await auth.requestCount()
        XCTAssertEqual(authRequestCount, 1)

        let decode = MFDSTransportStub(steps: [.response(Data("{}".utf8), 200)])
        do {
            _ = try await makeRepository(transport: decode).search(NutritionTestFixture.query())
            XCTFail("Expected decode error")
        } catch {
            XCTAssertEqual(error as? MFDSAnalysisError, .decoding)
        }
        let decodeRequestCount = await decode.requestCount()
        XCTAssertEqual(decodeRequestCount, 1)
    }

    func testURLSessionTimeoutMapsAndRetriesOnlyOnce() async throws {
        let transport = MFDSTransportStub(steps: [
            .failure(.timedOut), .failure(.timedOut)
        ])
        do {
            _ = try await makeRepository(transport: transport).search(NutritionTestFixture.query())
            XCTFail("Expected timeout")
        } catch {
            XCTAssertEqual(error as? MFDSAnalysisError, .timeout)
        }
        let requestCount = await transport.requestCount()
        XCTAssertEqual(requestCount, 2)
    }

    func testInvalidNutritionRowsAreExcluded() async throws {
        let invalid = NutritionTestFixture.item(basis: "기준 없음")
        let transport = MFDSTransportStub(steps: [
            .response(try NutritionTestFixture.response(items: [invalid]), 200),
            .response(try NutritionTestFixture.response(items: [invalid]), 200)
        ])
        let result = try await makeRepository(transport: transport).search(NutritionTestFixture.query())
        XCTAssertEqual(result.disposition, .notFound)
        XCTAssertTrue(result.candidates.isEmpty)
        XCTAssertEqual(result.source, .mfds)
    }

    func testSeedClearAliasMatchesWithoutRemote() async throws {
        let remote = NutritionRepositoryStub(error: .offline)
        let composite = CompositeNutritionRepository(remote: remote)
        let query = NutritionTestFixture.query(name: "흰밥", searchTerms: ["쌀밥"])

        let result = try await composite.search(query)

        XCTAssertEqual(result.disposition, .automatic)
        XCTAssertEqual(result.selected?.sourceCode, "seed")
        let remoteCallCount = await remote.callCount()
        XCTAssertEqual(remoteCallCount, 0)
    }

    func testEveryWhiteRiceAliasMatchesSeedWithoutRemote() async throws {
        for alias in ["흰쌀밥", "흰밥", "쌀밥", "백미밥", "백미", "밥"] {
            let remote = NutritionRepositoryStub(error: .offline)
            let composite = CompositeNutritionRepository(remote: remote)

            let result = try await composite.search(NutritionTestFixture.query(name: alias))

            XCTAssertEqual(result.disposition, .automatic, alias)
            XCTAssertEqual(result.source, .seed, alias)
            XCTAssertEqual(result.autoSelectReason, .seedExactAlias, alias)
            let remoteCallCount = await remote.callCount()
            XCTAssertEqual(remoteCallCount, 0, alias)
        }
    }

    func testBroadFoodSeedMatchFallsThroughToRemote() async throws {
        let match = NutritionTestFixture.match(name: "김치", representativeName: "김치")
        let remote = NutritionRepositoryStub(result: NutritionSearchResult(
            disposition: .selectionRequired,
            selected: nil,
            candidates: [match],
            source: .mfds,
            autoSelectReason: .broadFood
        ))
        let composite = CompositeNutritionRepository(remote: remote)

        let result = try await composite.search(NutritionTestFixture.query(name: "김치"))

        XCTAssertEqual(result.disposition, .selectionRequired)
        let remoteCallCount = await remote.callCount()
        XCTAssertEqual(remoteCallCount, 1)
    }

    func testSeedMissFallsBackToMFDS() async throws {
        let match = NutritionTestFixture.match(name: "라구파스타", representativeName: "라구파스타")
        let remote = NutritionRepositoryStub(result: NutritionSearchResult(
            disposition: .automatic, selected: match, candidates: [match]
        ))
        let composite = CompositeNutritionRepository(remote: remote)

        let result = try await composite.search(NutritionTestFixture.query(name: "라구파스타"))

        XCTAssertEqual(result.selected?.id, match.id)
        let remoteCallCount = await remote.callCount()
        XCTAssertEqual(remoteCallCount, 1)
    }

    func testMissingAPIKeyDoesNotBreakSeedButBlocksRemoteOnly() async throws {
        XCTAssertThrowsError(try MFDSConfiguration(apiKey: "")) {
            XCTAssertEqual($0 as? MFDSAnalysisError, .missingAPIKey)
        }
        let composite = CompositeNutritionRepository(remote: nil)
        let seed = try await composite.search(NutritionTestFixture.query(name: "흰밥"))
        XCTAssertEqual(seed.disposition, .automatic)
        do {
            _ = try await composite.search(NutritionTestFixture.query(name: "없는음식"))
            XCTFail("Expected missing key")
        } catch {
            XCTAssertEqual(error as? MFDSAnalysisError, .missingAPIKey)
        }
    }

    func testLogsContainOnlySafeRequestMetadata() async throws {
        let logger = RecordingMFDSLogger()
        let transport = MFDSTransportStub(steps: [
            .response(try NutritionTestFixture.response(items: []), 200),
            .response(try NutritionTestFixture.response(items: []), 200)
        ])
        _ = try await makeRepository(transport: transport, logger: logger)
            .search(NutritionTestFixture.query())
        let events = await logger.snapshot()
        let event = try XCTUnwrap(events.last)
        XCTAssertGreaterThan(event.queryLength, 0)
        XCTAssertEqual(event.statusCode, 200)
        XCTAssertEqual(event.resultCount, 0)
    }

    private func makeRepository(
        transport: MFDSTransportStub,
        logger: any MFDSEventLogging = RecordingMFDSLogger()
    ) throws -> MFDSNutritionRepository {
        try MFDSNutritionRepository(
            configuration: MFDSConfiguration(
                apiKey: "fixture-key-not-secret",
                maximumRetries: 1
            ),
            transport: transport,
            logger: logger
        )
    }
}
