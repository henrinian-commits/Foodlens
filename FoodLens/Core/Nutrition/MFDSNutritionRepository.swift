import Foundation
import OSLog

protocol MFDSHTTPTransport: Sendable {
    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

struct URLSessionMFDSTransport: MFDSHTTPTransport, @unchecked Sendable {
    let session: URLSession

    init(configuration: MFDSConfiguration) {
        let sessionConfiguration = URLSessionConfiguration.ephemeral
        sessionConfiguration.timeoutIntervalForRequest = configuration.requestTimeout
        sessionConfiguration.timeoutIntervalForResource = configuration.resourceTimeout
        sessionConfiguration.urlCache = URLCache(
            memoryCapacity: 2 * 1_024 * 1_024,
            diskCapacity: 10 * 1_024 * 1_024
        )
        session = URLSession(configuration: sessionConfiguration)
    }

    init(session: URLSession) {
        self.session = session
    }

    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await session.data(for: request)
        guard let response = response as? HTTPURLResponse else {
            throw MFDSAnalysisError.invalidResponse
        }
        return (data, response)
    }
}

struct MFDSLogEvent: Equatable, Sendable {
    let requestID: String
    let queryLength: Int
    let statusCode: Int?
    let resultCount: Int
    let cacheHit: Bool
    let durationMilliseconds: Int
    let outcome: String
}

protocol MFDSEventLogging: Sendable {
    func record(_ event: MFDSLogEvent) async
}

struct MFDSSystemLogger: MFDSEventLogging {
    private let logger = Logger(subsystem: "com.test.FoodLens", category: "MFDSNutrition")

    func record(_ event: MFDSLogEvent) async {
#if DEBUG
        logger.info("request=\(event.requestID, privacy: .public) query_length=\(event.queryLength) http_status=\(event.statusCode ?? 0) result_count=\(event.resultCount) cache_hit=\(event.cacheHit) duration_ms=\(event.durationMilliseconds) outcome=\(event.outcome, privacy: .public)")
#endif
    }
}

actor MFDSNutritionRepository: NutritionRepository {
    private let configuration: MFDSConfiguration
    private let transport: any MFDSHTTPTransport
    private let matcher: NutritionMatcher
    private let normalizer: NutritionNormalizer
    private let recordNormalizer: MFDSRecordNormalizer
    private let cache: NutritionSearchCache
    private let logger: any MFDSEventLogging
    private let resolutionLogger: any NutritionResolutionLogging

    init(
        configuration: MFDSConfiguration,
        transport: (any MFDSHTTPTransport)? = nil,
        matcher: NutritionMatcher = NutritionMatcher(),
        cache: NutritionSearchCache = NutritionSearchCache(),
        logger: any MFDSEventLogging = MFDSSystemLogger(),
        resolutionLogger: any NutritionResolutionLogging = NutritionResolutionSystemLogger()
    ) {
        self.configuration = configuration
        self.transport = transport ?? URLSessionMFDSTransport(configuration: configuration)
        self.matcher = matcher
        normalizer = NutritionNormalizer()
        recordNormalizer = MFDSRecordNormalizer()
        self.cache = cache
        self.logger = logger
        self.resolutionLogger = resolutionLogger
    }

    func search(_ query: NutritionSearchQuery) async throws -> NutritionSearchResult {
        let startedAt = Date()
        let requestID = UUID().uuidString.lowercased()
        let intent = normalizer.intent(for: query)
        let variants = intent.searchVariants()
        let cacheKey = variants.map {
            "\(normalizer.normalize($0.term).comparisonKey):\($0.specificity.rawValue)"
        }.joined(separator: "|")
        if let cached = await cache.value(for: cacheKey) {
            await log(requestID, query: query.name, startedAt: startedAt, status: nil,
                      count: cached.count, cacheHit: true, outcome: "cache_hit")
            let result = matcher.match(query: query, candidates: cached).sourced(.mfds)
            await resolutionLogger.record(.search(query: query, source: .mfds, result: result))
            return result
        }

        var allCandidates: [NutritionMatchCandidate] = []
        var lastStatus: Int?
        var lastError: Error?
        for variant in variants where variant.specificity != .genericFallback {
            do {
                let fetched = try await fetch(searchTerm: variant.term, requestID: requestID)
                lastStatus = fetched.statusCode
                allCandidates.append(contentsOf: fetched.candidates.map { candidate in
                    var annotated = candidate
                    annotated.matchedQuery = variant.term
                    annotated.querySpecificity = variant.specificity
                    return annotated
                })
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                lastError = error
                if allCandidates.isEmpty { throw error }
                break
            }
        }
        if allCandidates.isEmpty,
           let fallback = variants.first(where: { $0.specificity == .genericFallback }) {
            let fetched = try await fetch(searchTerm: fallback.term, requestID: requestID)
            lastStatus = fetched.statusCode
            allCandidates.append(contentsOf: fetched.candidates.map { candidate in
                var annotated = candidate
                annotated.matchedQuery = fallback.term
                annotated.querySpecificity = fallback.specificity
                return annotated
            })
        }
        if allCandidates.isEmpty, let lastError { throw lastError }
        let unique = deduplicate(allCandidates)
        await cache.store(unique, for: cacheKey)
        await log(requestID, query: query.name, startedAt: startedAt, status: lastStatus,
                  count: unique.count, cacheHit: false,
                  outcome: unique.isEmpty ? "empty" : "success")
        let result = matcher.match(query: query, candidates: unique).sourced(.mfds)
        await resolutionLogger.record(.search(query: query, source: .mfds, result: result))
        return result
    }

    func clearCache() async {
        await cache.clear()
    }

    private func fetch(
        searchTerm: String,
        requestID: String
    ) async throws -> (candidates: [NutritionMatchCandidate], statusCode: Int) {
        let request = try makeRequest(searchTerm: searchTerm)
        var attempt = 0
        while true {
            do {
                let (data, response) = try await transport.data(for: request)
                guard (200..<300).contains(response.statusCode) else {
                    throw error(for: response.statusCode)
                }
                let decoded: MFDSResponseDTO
                do {
                    decoded = try JSONDecoder().decode(MFDSResponseDTO.self, from: data)
                } catch {
                    throw MFDSAnalysisError.decoding
                }
                try validateHeader(decoded.header)
                return (
                    decoded.body.items.compactMap(recordNormalizer.candidate),
                    response.statusCode
                )
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                let mapped = map(error)
                guard mapped.isRetryable, attempt < configuration.maximumRetries else { throw mapped }
                attempt += 1
                try await Task.sleep(nanoseconds: 350_000_000)
            }
        }
    }

    private func deduplicate(
        _ candidates: [NutritionMatchCandidate]
    ) -> [NutritionMatchCandidate] {
        var unique: [String: NutritionMatchCandidate] = [:]
        for candidate in candidates {
            let identifier = candidate.id.trimmingCharacters(in: .whitespacesAndNewlines)
            let fallback = [
                normalizer.normalize(candidate.foodName).comparisonKey,
                candidate.basis.amount.formatted(.number.precision(.fractionLength(0...4))),
                candidate.basis.unit.rawValue
            ].joined(separator: "|")
            let key = identifier.isEmpty ? fallback : "\(candidate.sourceCode):\(identifier)"
            if let current = unique[key], current.querySpecificity.rank <= candidate.querySpecificity.rank {
                continue
            }
            unique[key] = candidate
        }
        return Array(unique.values)
    }

    private func makeRequest(searchTerm: String) throws -> URLRequest {
        guard var components = URLComponents(url: configuration.baseURL, resolvingAgainstBaseURL: false) else {
            throw MFDSAnalysisError.invalidConfiguration
        }
        components.queryItems = [
            URLQueryItem(name: "serviceKey", value: configuration.apiKey),
            URLQueryItem(name: "pageNo", value: "1"),
            URLQueryItem(name: "numOfRows", value: String(configuration.pageSize)),
            URLQueryItem(name: "type", value: "json"),
            URLQueryItem(name: "FOOD_NM_KR", value: searchTerm)
        ]
        guard let url = components.url else { throw MFDSAnalysisError.invalidConfiguration }
        var request = URLRequest(url: url, timeoutInterval: configuration.requestTimeout)
        request.httpMethod = "GET"
        request.cachePolicy = .reloadIgnoringLocalCacheData
        return request
    }

    private func validateHeader(_ header: MFDSResponseDTO.Header) throws {
        switch header.resultCode {
        case "00": return
        case "03": return
        case "20", "21", "30": throw MFDSAnalysisError.authentication
        case "22": throw MFDSAnalysisError.rateLimited
        default: throw MFDSAnalysisError.apiResult(code: String(header.resultCode.prefix(8)))
        }
    }

    private func error(for statusCode: Int) -> MFDSAnalysisError {
        switch statusCode {
        case 401, 403: .authentication
        case 429: .rateLimited
        case 500...599: .server(statusCode: statusCode)
        default: .client(statusCode: statusCode)
        }
    }

    private func map(_ error: Error) -> MFDSAnalysisError {
        if let error = error as? MFDSAnalysisError { return error }
        guard let error = error as? URLError else { return .invalidResponse }
        switch error.code {
        case .timedOut: return .timeout
        case .notConnectedToInternet, .networkConnectionLost, .cannotConnectToHost,
             .cannotFindHost, .dnsLookupFailed: return .offline
        default: return .invalidResponse
        }
    }

    private func log(
        _ requestID: String,
        query: String,
        startedAt: Date,
        status: Int?,
        count: Int,
        cacheHit: Bool,
        outcome: String
    ) async {
        await logger.record(MFDSLogEvent(
            requestID: requestID,
            queryLength: query.count,
            statusCode: status,
            resultCount: count,
            cacheHit: cacheHit,
            durationMilliseconds: max(Int(Date().timeIntervalSince(startedAt) * 1_000), 0),
            outcome: outcome
        ))
    }
}
