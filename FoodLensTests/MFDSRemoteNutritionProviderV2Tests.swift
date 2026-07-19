import XCTest
@testable import FoodLens

final class MFDSRemoteNutritionProviderV2Tests: XCTestCase {
    func testURLSessionTransportUsesRequestAndResourceTimeouts() throws {
        let configuration = try MFDSConfiguration(
            apiKey: "test-key",
            requestTimeout: 7,
            resourceTimeout: 11
        )
        let transport = URLSessionMFDSTransport(configuration: configuration)
        XCTAssertEqual(transport.session.configuration.timeoutIntervalForRequest, 7)
        XCTAssertEqual(transport.session.configuration.timeoutIntervalForResource, 11)
    }

    func testAdapterPropagatesCancellationToRepository() async {
        let repository = CancellationProbeNutritionRepository()
        let provider = MFDSRemoteNutritionProvider(repository: repository)
        let request = NutritionResolutionRequest(
            candidate: NutritionPipelineV2TestSupport.candidate("취소 테스트"),
            generationID: UUID(),
            runID: UUID(),
            revision: 0
        )
        let task = Task { try await provider.search(request) }
        let started = await NutritionPipelineV2TestSupport.waitUntil {
            await repository.snapshot().started
        }
        XCTAssertTrue(started)

        task.cancel()
        _ = await task.result

        let snapshot = await repository.snapshot()
        XCTAssertTrue(snapshot.cancelled)
        XCTAssertEqual(snapshot.waiters, 0)
    }

    func testURLSessionTransportCancellationCancelsUnderlyingRequest() async {
        let probe = URLProtocolCancellationProbe()
        CancellationObservingURLProtocol.probe = probe
        defer { CancellationObservingURLProtocol.probe = nil }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [CancellationObservingURLProtocol.self]
        configuration.timeoutIntervalForRequest = 7
        configuration.timeoutIntervalForResource = 11
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }
        let transport = URLSessionMFDSTransport(session: session)
        let request = URLRequest(url: URL(string: "https://example.test/mfds")!)
        let task = Task { try await transport.data(for: request) }
        await probe.waitUntilStarted()

        task.cancel()
        let result = await task.result

        guard case .failure(let error) = result else {
            return XCTFail("Expected cancelled URLSession request")
        }
        let isCancellation = error is CancellationError
            || (error as? URLError)?.code == .cancelled
        XCTAssertTrue(isCancellation)
        let snapshot = await probe.snapshot()
        XCTAssertEqual(snapshot.started, 1)
    }
}

private actor CancellationProbeNutritionRepository: NutritionRepository {
    private var continuation: CheckedContinuation<NutritionSearchResult, Error>?
    private var didStart = false
    private var didCancel = false

    func search(_ query: NutritionSearchQuery) async throws -> NutritionSearchResult {
        didStart = true
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                self.continuation = continuation
            }
        } onCancel: {
            Task { await self.cancel() }
        }
    }

    func snapshot() -> (started: Bool, cancelled: Bool, waiters: Int) {
        (didStart, didCancel, continuation == nil ? 0 : 1)
    }

    private func cancel() {
        guard let continuation else { return }
        self.continuation = nil
        didCancel = true
        continuation.resume(throwing: CancellationError())
    }
}

private actor URLProtocolCancellationProbe {
    struct Snapshot { let started: Int }
    private var startCount = 0
    private var startWaiters: [CheckedContinuation<Void, Never>] = []

    func started() {
        startCount += 1
        let waiters = startWaiters
        startWaiters.removeAll()
        for waiter in waiters { waiter.resume() }
    }

    func waitUntilStarted() async {
        if startCount > 0 { return }
        await withCheckedContinuation { startWaiters.append($0) }
    }

    func snapshot() -> Snapshot { Snapshot(started: startCount) }
}

private final class CancellationObservingURLProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var probe: URLProtocolCancellationProbe?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let probe = Self.probe else { return }
        Task { await probe.started() }
    }

    override func stopLoading() {}
}
