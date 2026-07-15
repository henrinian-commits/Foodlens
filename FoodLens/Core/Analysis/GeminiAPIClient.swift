import Foundation
import OSLog

protocol GeminiHTTPTransport: Sendable {
    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

struct URLSessionGeminiTransport: GeminiHTTPTransport, @unchecked Sendable {
    let session: URLSession

    init(configuration: GeminiConfiguration) {
        let sessionConfiguration = URLSessionConfiguration.ephemeral
        sessionConfiguration.timeoutIntervalForRequest = configuration.requestTimeout
        sessionConfiguration.timeoutIntervalForResource = configuration.resourceTimeout
        session = URLSession(configuration: sessionConfiguration)
    }

    init(session: URLSession) {
        self.session = session
    }

    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await session.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw GeminiAnalysisError.transport
        }
        return (data, httpResponse)
    }
}

struct GeminiLogEvent: Equatable, Sendable {
    let requestID: String
    let profile: GeminiModelProfile
    let startedAt: Date
    let endedAt: Date
    let httpStatusPresent: Bool
    let candidateCount: Int
    let finishReason: String?
    let promptBlockReasonPresent: Bool
    let responseTextByteCount: Int
    let failureStage: GeminiFailureStage?
    let semanticViolation: GeminiSemanticViolation?
    let modelFailureReason: FoodAnalysisFailureReason?
    let acceptedCandidateCount: Int
    let rejectedCandidateCount: Int
    let seedMatchCount: Int
    let seedMissCount: Int
    let outcome: String

    var latencyMilliseconds: Int {
        max(Int(endedAt.timeIntervalSince(startedAt) * 1_000), 0)
    }
}

protocol GeminiEventLogging: Sendable {
    func record(_ event: GeminiLogEvent) async
}

struct GeminiSystemLogger: GeminiEventLogging {
    private let logger = Logger(subsystem: "com.example.FoodLens", category: "GeminiAnalysis")

    func record(_ event: GeminiLogEvent) async {
#if DEBUG
        let finishReason = event.finishReason ?? "none"
        let failureStage = event.failureStage?.rawValue ?? "none"
        let semanticViolation = event.semanticViolation?.rawValue ?? "none"
        let modelFailureReason = event.modelFailureReason?.rawValue ?? "none"
        let message = "request=\(event.requestID) profile=\(event.profile.rawValue) http_status_present=\(event.httpStatusPresent) candidate_count=\(event.candidateCount) finish_reason=\(finishReason) prompt_block_present=\(event.promptBlockReasonPresent) response_text_bytes=\(event.responseTextByteCount) failure_stage=\(failureStage) semantic_code=\(semanticViolation) model_failure_reason=\(modelFailureReason) accepted=\(event.acceptedCandidateCount) rejected=\(event.rejectedCandidateCount) seed_match=\(event.seedMatchCount) seed_miss=\(event.seedMissCount) latency_ms=\(event.latencyMilliseconds) outcome=\(event.outcome)"
        logger.info("\(message, privacy: .public)")
        print("[GeminiAnalysis] \(message)")
#endif
    }
}

protocol GeminiSleeping: Sendable {
    func sleep(nanoseconds: UInt64) async throws
}

struct TaskGeminiSleeper: GeminiSleeping {
    func sleep(nanoseconds: UInt64) async throws {
        try await Task.sleep(nanoseconds: nanoseconds)
    }
}

private struct GeminiResponseMetadata: Sendable {
    var candidateCount = 0
    var finishReason: String?
    var promptBlockReasonPresent = false
    var responseTextByteCount = 0
}

private struct GeminiResponseFailure: Error {
    let error: GeminiAnalysisError
    let metadata: GeminiResponseMetadata
}

struct GeminiAPIClient {
    let configuration: GeminiConfiguration
    let transport: any GeminiHTTPTransport
    let logger: any GeminiEventLogging
    let sleeper: any GeminiSleeping

    init(
        configuration: GeminiConfiguration,
        transport: (any GeminiHTTPTransport)? = nil,
        logger: any GeminiEventLogging = GeminiSystemLogger(),
        sleeper: any GeminiSleeping = TaskGeminiSleeper()
    ) {
        self.configuration = configuration
        self.transport = transport ?? URLSessionGeminiTransport(configuration: configuration)
        self.logger = logger
        self.sleeper = sleeper
    }

    func analyze(_ image: PreparedImage, requestID: UUID = UUID()) async throws -> GeminiAnalysisResponseDTO {
        let startedAt = Date()
        let requestIDString = requestID.uuidString.lowercased()
        let request: URLRequest
        do {
            request = try makeRequest(image: image, requestID: requestID)
        } catch let error as GeminiAnalysisError {
            await record(requestID: requestIDString, startedAt: startedAt,
                failureStage: .requestCreation, outcome: "request_creation_failed")
            throw error
        } catch {
            await record(requestID: requestIDString, startedAt: startedAt,
                failureStage: .requestCreation, outcome: "request_creation_failed")
            throw GeminiAnalysisError.invalidConfiguration
        }

        await record(requestID: requestIDString, startedAt: startedAt, outcome: "request_started")
        var attempt = 0
        while true {
            do {
                try Task.checkCancellation()
                let (data, response) = try await transport.data(for: request)
                let statusCode = response.statusCode
                if isRetryable(statusCode), attempt < configuration.maximumRetries {
                    await record(requestID: requestIDString, startedAt: startedAt,
                        httpStatusPresent: true, failureStage: .httpStatus, outcome: "http_retry")
                    try await waitBeforeRetry(attempt: attempt)
                    attempt += 1
                    continue
                }
                guard (200..<300).contains(statusCode) else {
                    await record(requestID: requestIDString, startedAt: startedAt,
                        httpStatusPresent: true, failureStage: .httpStatus, outcome: "http_error")
                    throw error(for: statusCode)
                }

                do {
                    let (decoded, metadata) = try decodeResponse(data)
                    await record(requestID: requestIDString, startedAt: startedAt,
                        httpStatusPresent: true, metadata: metadata, outcome: "json_decode_success")
                    return decoded
                } catch let failure as GeminiResponseFailure {
                    await record(requestID: requestIDString, startedAt: startedAt,
                        httpStatusPresent: true, metadata: failure.metadata,
                        failureStage: failure.error.failureStage,
                        semanticViolation: failure.error.semanticViolation,
                        outcome: "response_failed")
                    throw failure.error
                }
            } catch is CancellationError {
                await record(requestID: requestIDString, startedAt: startedAt,
                    failureStage: .cancelled, outcome: "cancelled")
                throw GeminiAnalysisError.cancelled
            } catch let error as GeminiAnalysisError {
                if error.failureStage == .httpStatus {
                    throw error
                }
                if [.promptBlocked, .candidateFinishReason, .emptyCandidates, .emptyResponseText, .jsonDecode]
                    .contains(error.failureStage) {
                    throw error
                }
                await record(requestID: requestIDString, startedAt: startedAt,
                    failureStage: error.failureStage, outcome: "request_failed")
                throw error
            } catch {
                let mapped = mapTransportError(error)
                await record(requestID: requestIDString, startedAt: startedAt,
                    failureStage: mapped.failureStage,
                    outcome: mapped == .timeout ? "timeout" : "transport_failed")
                throw mapped
            }
        }
    }

    func makeRequest(image: PreparedImage, requestID: UUID) throws -> URLRequest {
        var request = try makeBaseRequest(requestID: requestID)
        do {
            request.httpBody = try JSONEncoder().encode(GeminiRequestDTO(image: image, configuration: configuration))
        } catch {
            throw GeminiAnalysisError.invalidConfiguration
        }
        return request
    }

    func recordAnalysisResult(
        requestID: UUID,
        startedAt: Date,
        failureStage: GeminiFailureStage? = nil,
        semanticViolation: GeminiSemanticViolation? = nil,
        modelFailureReason: FoodAnalysisFailureReason? = nil,
        acceptedCandidateCount: Int = 0,
        rejectedCandidateCount: Int = 0,
        seedMatchCount: Int = 0,
        seedMissCount: Int = 0,
        outcome: String
    ) async {
        await record(
            requestID: requestID.uuidString.lowercased(),
            startedAt: startedAt,
            failureStage: failureStage,
            semanticViolation: semanticViolation,
            modelFailureReason: modelFailureReason,
            acceptedCandidateCount: acceptedCandidateCount,
            rejectedCandidateCount: rejectedCandidateCount,
            seedMatchCount: seedMatchCount,
            seedMissCount: seedMissCount,
            outcome: outcome
        )
    }

    private func makeBaseRequest(requestID: UUID) throws -> URLRequest {
        var components = URLComponents(url: configuration.baseURL, resolvingAgainstBaseURL: false)
        let basePath = components?.path.trimmingCharacters(in: CharacterSet(charactersIn: "/")) ?? ""
        let prefix = basePath.isEmpty ? "" : "/\(basePath)"
        components?.path = "\(prefix)/v1beta/models/\(configuration.modelName):generateContent"
        guard let url = components?.url else { throw GeminiAnalysisError.invalidConfiguration }

        var request = URLRequest(url: url, timeoutInterval: configuration.requestTimeout)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(configuration.apiKey, forHTTPHeaderField: "x-goog-api-key")
        request.setValue(requestID.uuidString.lowercased(), forHTTPHeaderField: "X-Request-ID")
        return request
    }

    private func decodeResponse(
        _ data: Data
    ) throws -> (GeminiAnalysisResponseDTO, GeminiResponseMetadata) {
        var metadata = GeminiResponseMetadata()
        let envelope: GeminiResponseDTO
        do {
            envelope = try JSONDecoder().decode(GeminiResponseDTO.self, from: data)
        } catch {
            throw GeminiResponseFailure(error: .decoding, metadata: metadata)
        }

        metadata.candidateCount = envelope.candidates?.count ?? 0
        metadata.promptBlockReasonPresent = envelope.promptFeedback?.blockReason != nil
        if metadata.promptBlockReasonPresent {
            throw GeminiResponseFailure(error: .promptBlocked, metadata: metadata)
        }
        guard let candidate = envelope.candidates?.first else {
            throw GeminiResponseFailure(error: .emptyCandidates, metadata: metadata)
        }

        metadata.finishReason = candidate.finishReason.map { String($0.prefix(40)) }
        let blockedReasons = ["SAFETY", "BLOCKLIST", "PROHIBITED_CONTENT", "SPII", "RECITATION", "IMAGE_SAFETY"]
        if let reason = candidate.finishReason, blockedReasons.contains(reason) {
            throw GeminiResponseFailure(error: .candidateFinishReason(reason), metadata: metadata)
        }

        let text = candidate.content?.parts.compactMap(\.text).joined() ?? ""
        metadata.responseTextByteCount = text.lengthOfBytes(using: .utf8)
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let payload = text.data(using: .utf8) else {
            if let reason = candidate.finishReason, reason != "STOP" {
                throw GeminiResponseFailure(error: .candidateFinishReason(reason), metadata: metadata)
            }
            throw GeminiResponseFailure(error: .emptyResponseText, metadata: metadata)
        }
        do {
            return (try JSONDecoder().decode(GeminiAnalysisResponseDTO.self, from: payload), metadata)
        } catch {
            throw GeminiResponseFailure(error: .decoding, metadata: metadata)
        }
    }

    private func isRetryable(_ statusCode: Int) -> Bool {
        statusCode == 429 || (500...599).contains(statusCode)
    }

    private func error(for statusCode: Int) -> GeminiAnalysisError {
        switch statusCode {
        case 400: .badRequest
        case 401, 403: .authentication
        case 413: .payloadTooLarge
        case 429: .rateLimited
        case 500...599: .server(statusCode: statusCode)
        default: .transport
        }
    }

    private func mapTransportError(_ error: Error) -> GeminiAnalysisError {
        guard let urlError = error as? URLError else { return .transport }
        return switch urlError.code {
        case .cancelled: .cancelled
        case .timedOut: .timeout
        case .notConnectedToInternet, .networkConnectionLost, .cannotFindHost, .cannotConnectToHost,
             .dnsLookupFailed: .offline
        default: .transport
        }
    }

    private func waitBeforeRetry(attempt: Int) async throws {
        let multiplier = UInt64(1 << min(attempt, 8))
        let base = configuration.initialBackoffNanoseconds * multiplier
        let jitter = base == 0 ? 0 : UInt64.random(in: 0...(base / 4))
        try await sleeper.sleep(nanoseconds: base + jitter)
    }

    private func record(
        requestID: String,
        startedAt: Date,
        httpStatusPresent: Bool = false,
        metadata: GeminiResponseMetadata = GeminiResponseMetadata(),
        failureStage: GeminiFailureStage? = nil,
        semanticViolation: GeminiSemanticViolation? = nil,
        modelFailureReason: FoodAnalysisFailureReason? = nil,
        acceptedCandidateCount: Int = 0,
        rejectedCandidateCount: Int = 0,
        seedMatchCount: Int = 0,
        seedMissCount: Int = 0,
        outcome: String
    ) async {
        await logger.record(GeminiLogEvent(
            requestID: requestID,
            profile: configuration.profile,
            startedAt: startedAt,
            endedAt: Date(),
            httpStatusPresent: httpStatusPresent,
            candidateCount: metadata.candidateCount,
            finishReason: metadata.finishReason,
            promptBlockReasonPresent: metadata.promptBlockReasonPresent,
            responseTextByteCount: metadata.responseTextByteCount,
            failureStage: failureStage,
            semanticViolation: semanticViolation,
            modelFailureReason: modelFailureReason,
            acceptedCandidateCount: acceptedCandidateCount,
            rejectedCandidateCount: rejectedCandidateCount,
            seedMatchCount: seedMatchCount,
            seedMissCount: seedMissCount,
            outcome: outcome
        ))
    }
}

private extension GeminiAnalysisError {
    var semanticViolation: GeminiSemanticViolation? {
        guard case .semanticValidation(let violation) = self else { return nil }
        return violation
    }
}
