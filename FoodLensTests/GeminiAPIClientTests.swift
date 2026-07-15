import XCTest
@testable import FoodLens

final class GeminiAPIClientTests: XCTestCase {
    func testRequestContainsInlineJPEGAndRequestID() async throws {
        let transport = GeminiTransportStub(steps: [.response(try GeminiTestFixture.envelope(), 200)])
        let client = try makeClient(transport: transport)
        let image = GeminiTestFixture.preparedImage()
        _ = try await client.analyze(image)

        let recordedRequest = await transport.firstRequest()
        let request = try XCTUnwrap(recordedRequest)
        let body = try XCTUnwrap(request.httpBody)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        let contents = try XCTUnwrap(json["contents"] as? [[String: Any]])
        let parts = try XCTUnwrap(contents.first?["parts"] as? [[String: Any]])
        let inline = try XCTUnwrap(parts.compactMap { $0["inlineData"] as? [String: Any] }.first)
        XCTAssertEqual(inline["mimeType"] as? String, "image/jpeg")
        XCTAssertEqual(inline["data"] as? String, image.jpegData.base64EncodedString())
        XCTAssertNotNil(request.value(forHTTPHeaderField: "X-Request-ID"))
    }

    func testFastRequestContainsPinnedModelJSONSchemaAndMinimalThinkingLevel() async throws {
        let transport = GeminiTransportStub(steps: [.response(try GeminiTestFixture.envelope(), 200)])
        let client = try makeClient(transport: transport)
        _ = try await client.analyze(GeminiTestFixture.preparedImage())

        let recordedRequest = await transport.firstRequest()
        let request = try XCTUnwrap(recordedRequest)
        XCTAssertTrue(try XCTUnwrap(request.url).path.contains(GeminiModelProfile.fast.modelName))
        XCTAssertFalse(try XCTUnwrap(request.url).absoluteString.contains("latest"))
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: request.httpBody!) as? [String: Any])
        let generation = try XCTUnwrap(json["generationConfig"] as? [String: Any])
        let thinking = try XCTUnwrap(generation["thinkingConfig"] as? [String: Any])
        XCTAssertEqual(generation["responseMimeType"] as? String, "application/json")
        XCTAssertEqual(thinking["thinkingLevel"] as? String, "minimal")
        XCTAssertNil(generation["temperature"])
        XCTAssertNil(generation["topP"])
        XCTAssertNil(generation["topK"])
        XCTAssertEqual(generation["maxOutputTokens"] as? Int, 1_536)
        XCTAssertEqual(generation["mediaResolution"] as? String, "MEDIA_RESOLUTION_MEDIUM")
        XCTAssertNotNil(generation["responseJsonSchema"] as? [String: Any])
        XCTAssertNil(generation["responseSchema"])
    }

    func testRequestAndResourceTimeoutsUseConfigurationDefaults() throws {
        let configuration = try GeminiTestFixture.configuration()
        let client = GeminiAPIClient(configuration: configuration)
        let request = try client.makeRequest(image: GeminiTestFixture.preparedImage(), requestID: UUID())
        let transport = URLSessionGeminiTransport(configuration: configuration)

        XCTAssertEqual(request.timeoutInterval, 45)
        XCTAssertEqual(transport.session.configuration.timeoutIntervalForRequest, 45)
        XCTAssertEqual(transport.session.configuration.timeoutIntervalForResource, 60)
    }

    func testAccurateProfileUsesLowThinkingAndAccurateLimits() async throws {
        let configuration = try GeminiTestFixture.configuration(profile: .accurate)
        let transport = GeminiTransportStub(steps: [.response(try GeminiTestFixture.envelope(), 200)])
        let client = GeminiAPIClient(configuration: configuration, transport: transport)
        _ = try await client.analyze(GeminiTestFixture.preparedImage())

        let recordedRequest = await transport.firstRequest()
        let request = try XCTUnwrap(recordedRequest)
        let generation = try XCTUnwrap(
            (JSONSerialization.jsonObject(with: request.httpBody!) as? [String: Any])?["generationConfig"] as? [String: Any]
        )
        let thinking = try XCTUnwrap(generation["thinkingConfig"] as? [String: Any])
        XCTAssertTrue(try XCTUnwrap(request.url).path.contains(GeminiModelProfile.accurate.modelName))
        XCTAssertEqual(thinking["thinkingLevel"] as? String, "low")
        XCTAssertEqual(generation["maxOutputTokens"] as? Int, 2_048)
        XCTAssertEqual(request.timeoutInterval, 75)
        XCTAssertEqual(URLSessionGeminiTransport(configuration: configuration).session.configuration.timeoutIntervalForResource, 90)
    }

    func testMediaResolutionCanUseLowForComparison() async throws {
        let configuration = try GeminiTestFixture.configuration(mediaResolutionOverride: .low)
        let request = try GeminiAPIClient(configuration: configuration)
            .makeRequest(image: GeminiTestFixture.preparedImage(), requestID: UUID())
        let generation = try XCTUnwrap(
            (JSONSerialization.jsonObject(with: request.httpBody!) as? [String: Any])?["generationConfig"] as? [String: Any]
        )
        XCTAssertEqual(generation["mediaResolution"] as? String, "MEDIA_RESOLUTION_LOW")
    }

    func testNormalJSONIsParsed() async throws {
        let transport = GeminiTransportStub(steps: [.response(try GeminiTestFixture.envelope(), 200)])
        let result = try await makeClient(transport: transport).analyze(GeminiTestFixture.preparedImage())
        XCTAssertEqual(result.foods.first?.nameKo, "흰밥")
        XCTAssertTrue(result.isAnalyzable)
    }

    func testMalformedJSONIsRejected() async throws {
        let data = Data(#"{"candidates":[{"content":{"parts":[{"text":"not-json"}]}}]}"#.utf8)
        let transport = GeminiTransportStub(steps: [.response(data, 200)])
        await assertError(.decoding) {
            _ = try await self.makeClient(transport: transport).analyze(GeminiTestFixture.preparedImage())
        }
    }

    func test401And403MapToAuthentication() async throws {
        for status in [401, 403] {
            let transport = GeminiTransportStub(steps: [.response(Data(), status)])
            await assertError(.authentication) {
                _ = try await self.makeClient(transport: transport).analyze(GeminiTestFixture.preparedImage())
            }
        }
    }

    func test413MapsToPayloadTooLarge() async throws {
        let transport = GeminiTransportStub(steps: [.response(Data(), 413)])
        await assertError(.payloadTooLarge) {
            _ = try await self.makeClient(transport: transport).analyze(GeminiTestFixture.preparedImage())
        }
    }

    func test429RetriesTwiceThenSucceeds() async throws {
        let sleeper = RecordingGeminiSleeper()
        let transport = GeminiTransportStub(steps: [
            .response(Data(), 429), .response(Data(), 429),
            .response(try GeminiTestFixture.envelope(), 200)
        ])
        _ = try await makeClient(transport: transport, sleeper: sleeper, maximumRetries: 2)
            .analyze(GeminiTestFixture.preparedImage())
        let requestCount = await transport.requestCount()
        let sleepCount = await sleeper.callCount()
        XCTAssertEqual(requestCount, 3)
        XCTAssertEqual(sleepCount, 2)
    }

    func test5xxRetriesTwiceThenReturnsServerError() async throws {
        let sleeper = RecordingGeminiSleeper()
        let transport = GeminiTransportStub(steps: [
            .response(Data(), 503), .response(Data(), 503), .response(Data(), 503)
        ])
        await assertError(.server(statusCode: 503)) {
            _ = try await self.makeClient(transport: transport, sleeper: sleeper, maximumRetries: 2)
                .analyze(GeminiTestFixture.preparedImage())
        }
        let requestCount = await transport.requestCount()
        let sleepCount = await sleeper.callCount()
        XCTAssertEqual(requestCount, 3)
        XCTAssertEqual(sleepCount, 2)
    }

    func testTimeoutMapsWithoutRetry() async throws {
        let transport = GeminiTransportStub(steps: [.failure(.timedOut)])
        await assertError(.timeout) {
            _ = try await self.makeClient(transport: transport).analyze(GeminiTestFixture.preparedImage())
        }
        let requestCount = await transport.requestCount()
        XCTAssertEqual(requestCount, 1)
    }

    func testURLSessionTimedOutErrorMapsWithoutRetry() async throws {
        let sessionConfiguration = URLSessionConfiguration.ephemeral
        sessionConfiguration.protocolClasses = [TimedOutURLProtocol.self]
        let session = URLSession(configuration: sessionConfiguration)
        let transport = URLSessionGeminiTransport(session: session)
        let logger = RecordingGeminiLogger()

        await assertError(.timeout) {
            _ = try await self.makeClient(transport: transport, logger: logger)
                .analyze(GeminiTestFixture.preparedImage())
        }

        let event = (await logger.snapshot()).last
        XCTAssertFalse(try XCTUnwrap(event).httpStatusPresent)
        XCTAssertEqual(event?.failureStage, .timeout)
        XCTAssertEqual(event?.outcome, "timeout")
    }

    func testCancellationMapsWithoutRetry() async throws {
        let transport = GeminiTransportStub(steps: [.failure(.cancelled)])
        await assertError(.cancelled) {
            _ = try await self.makeClient(transport: transport).analyze(GeminiTestFixture.preparedImage())
        }
        let requestCount = await transport.requestCount()
        XCTAssertEqual(requestCount, 1)
    }

    func testMissingAPIKeyFailsConfiguration() {
        XCTAssertThrowsError(try GeminiConfiguration(apiKey: "  ")) { error in
            XCTAssertEqual(error as? GeminiAnalysisError, .missingAPIKey)
        }
    }

    func testDefaultConfigurationUsesFastProfile() throws {
        let configuration = try GeminiTestFixture.configuration()

        XCTAssertEqual(configuration.profile, .fast)
        XCTAssertEqual(configuration.modelName, "gemini-3.1-flash-lite")
        XCTAssertEqual(configuration.requestTimeout, 45)
        XCTAssertEqual(configuration.resourceTimeout, 60)
        XCTAssertEqual(configuration.maxOutputTokens, 1_536)
    }

    func testLogsContainMetadataButNotAPIKeyOrImage() async throws {
        let logger = RecordingGeminiLogger()
        let transport = GeminiTransportStub(steps: [.response(try GeminiTestFixture.envelope(), 200)])
        let image = GeminiTestFixture.preparedImage(data: Data([1, 2, 3, 4, 5]))
        _ = try await makeClient(transport: transport, logger: logger).analyze(image)

        let events = await logger.snapshot()
        XCTAssertEqual(events.first?.profile, .fast)
        XCTAssertEqual(events.last?.candidateCount, 1)
        XCTAssertGreaterThan(events.last?.responseTextByteCount ?? 0, 0)
        XCTAssertNil(events.last?.failureStage)
        let logText = String(describing: events)
        XCTAssertFalse(logText.contains(GeminiTestFixture.dummyAPIKey))
        XCTAssertFalse(logText.contains(image.jpegData.base64EncodedString()))
    }

    func testPromptBlockedResponseHasPromptBlockedStage() async throws {
        let data = try JSONSerialization.data(withJSONObject: [
            "promptFeedback": ["blockReason": "SAFETY"]
        ])
        let transport = GeminiTransportStub(steps: [.response(data, 200)])
        let logger = RecordingGeminiLogger()
        await assertError(.promptBlocked) {
            _ = try await self.makeClient(transport: transport, logger: logger)
                .analyze(GeminiTestFixture.preparedImage())
        }
        let event = await logger.snapshot().last
        XCTAssertEqual(event?.failureStage, .promptBlocked)
        XCTAssertTrue(try XCTUnwrap(event).promptBlockReasonPresent)
    }

    func testEmptyCandidatesHasDistinctStage() async throws {
        let data = try JSONSerialization.data(withJSONObject: ["candidates": []])
        let transport = GeminiTransportStub(steps: [.response(data, 200)])
        let logger = RecordingGeminiLogger()

        await assertError(.emptyCandidates) {
            _ = try await self.makeClient(transport: transport, logger: logger)
                .analyze(GeminiTestFixture.preparedImage())
        }

        let event = await logger.snapshot().last
        XCTAssertEqual(event?.failureStage, .emptyCandidates)
        XCTAssertEqual(event?.candidateCount, 0)
    }

    func testCandidateSafetyFinishReasonHasDistinctStage() async throws {
        let data = try JSONSerialization.data(withJSONObject: [
            "candidates": [["finishReason": "SAFETY"]]
        ])
        let transport = GeminiTransportStub(steps: [.response(data, 200)])
        let logger = RecordingGeminiLogger()

        await assertError(.candidateFinishReason("SAFETY")) {
            _ = try await self.makeClient(transport: transport, logger: logger)
                .analyze(GeminiTestFixture.preparedImage())
        }

        let event = await logger.snapshot().last
        XCTAssertEqual(event?.failureStage, .candidateFinishReason)
        XCTAssertEqual(event?.finishReason, "SAFETY")
    }

    func testJSONDecodeFailureHasTextByteCountWithoutResponseBody() async throws {
        let data = Data(#"{"candidates":[{"content":{"parts":[{"text":"not-json"}]},"finishReason":"STOP"}]}"#.utf8)
        let transport = GeminiTransportStub(steps: [.response(data, 200)])
        let logger = RecordingGeminiLogger()

        await assertError(.decoding) {
            _ = try await self.makeClient(transport: transport, logger: logger)
                .analyze(GeminiTestFixture.preparedImage())
        }

        let event = await logger.snapshot().last
        XCTAssertEqual(event?.failureStage, .jsonDecode)
        XCTAssertEqual(event?.responseTextByteCount, 8)
    }

    private func makeClient(
        transport: any GeminiHTTPTransport,
        logger: any GeminiEventLogging = RecordingGeminiLogger(),
        sleeper: any GeminiSleeping = RecordingGeminiSleeper(),
        maximumRetries: Int = 0
    ) throws -> GeminiAPIClient {
        GeminiAPIClient(
            configuration: try GeminiTestFixture.configuration(maximumRetries: maximumRetries),
            transport: transport,
            logger: logger,
            sleeper: sleeper
        )
    }

    private func assertError(
        _ expected: GeminiAnalysisError,
        operation: () async throws -> Void
    ) async {
        do {
            try await operation()
            XCTFail("Expected \(expected)")
        } catch {
            XCTAssertEqual(error as? GeminiAnalysisError, expected)
        }
    }
}

private final class TimedOutURLProtocol: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        client?.urlProtocol(self, didFailWithError: URLError(.timedOut))
    }

    override func stopLoading() {}
}
