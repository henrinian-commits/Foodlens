import XCTest
@testable import FoodLens

@MainActor
final class AnalysisCoordinatorV2CandidateOwnershipTests: XCTestCase {
    func testNameEditRestartsOnlyAAndKeepsBInitialAttempt() async throws {
        let context = try makeContext()
        await start(context)
        let oldRevision = context.coordinator.nutritionRevision(candidateID: context.a.id)
        var edited = context.coordinator.candidates.first { $0.id == context.a.id }!
        edited.name = "수정 원격 A"
        edited.searchName = edited.name
        edited.searchTerms = [edited.name]
        context.coordinator.updateCandidate(edited)

        XCTAssertEqual(context.coordinator.nutritionRevision(candidateID: context.a.id), oldRevision! + 1)
        XCTAssertEqual(context.coordinator.nutritionRevision(candidateID: context.b.id), 0)
        await context.provider.release(name: context.a.name, unit: .gram)
        let editedStarted = await waitForCalls(
            context.provider, name: edited.name, unit: .gram, count: 1
        )
        XCTAssertTrue(editedStarted)
        await context.provider.release(name: context.b.name, unit: .gram)
        await context.provider.release(name: edited.name, unit: .gram)
        await context.coordinator.waitForNutritionResolution()

        assertResolved(context.coordinator, ids: [context.a.id, context.b.id])
        let bCalls = await context.provider.calls(name: context.b.name, unit: .gram)
        let oldACalls = await context.provider.calls(name: context.a.name, unit: .gram)
        let editedCalls = await context.provider.calls(name: edited.name, unit: .gram)
        XCTAssertEqual(bCalls, 1)
        XCTAssertEqual(oldACalls, 1)
        XCTAssertEqual(editedCalls, 1)
        XCTAssertEqual(context.coordinator.candidates.first { $0.id == context.a.id }?.name, edited.name)
    }

    func testUnitEditRestartsOnlyAAndBIsNotDuplicated() async throws {
        let context = try makeContext()
        await start(context)
        var edited = context.coordinator.candidates.first { $0.id == context.a.id }!
        edited.portion = portion(100, unit: .milliliter)
        context.coordinator.updateCandidate(edited)

        await context.provider.release(name: context.a.name, unit: .gram)
        let editedStarted = await waitForCalls(
            context.provider, name: context.a.name, unit: .milliliter, count: 1
        )
        XCTAssertTrue(editedStarted)
        await context.provider.release(name: context.b.name, unit: .gram)
        await context.provider.release(name: context.a.name, unit: .milliliter)
        await context.coordinator.waitForNutritionResolution()

        assertResolved(context.coordinator, ids: [context.a.id, context.b.id])
        let bCalls = await context.provider.calls(name: context.b.name, unit: .gram)
        let gramCalls = await context.provider.calls(name: context.a.name, unit: .gram)
        let milliliterCalls = await context.provider.calls(name: context.a.name, unit: .milliliter)
        XCTAssertEqual(bCalls, 1)
        XCTAssertEqual(gramCalls, 1)
        XCTAssertEqual(milliliterCalls, 1)
    }

    func testPortionEditKeepsBothInitialCallsAndUsesLatestAmount() async throws {
        let context = try makeContext()
        await start(context)
        let searchRevision = context.coordinator.nutritionRevision(candidateID: context.a.id)
        var edited = context.coordinator.candidates.first { $0.id == context.a.id }!
        edited.portion = portion(250)
        context.coordinator.updateCandidate(edited)

        XCTAssertEqual(context.coordinator.nutritionRevision(candidateID: context.a.id), searchRevision)
        XCTAssertEqual(context.coordinator.nutritionPortionRevision(candidateID: context.a.id), 1)
        await context.provider.releaseAll()
        await context.coordinator.waitForNutritionResolution()

        assertResolved(context.coordinator, ids: [context.a.id, context.b.id])
        XCTAssertEqual(context.coordinator.candidates.first { $0.id == context.a.id }?.nutrition.energyKcal, 500)
        let aCalls = await context.provider.calls(name: context.a.name, unit: .gram)
        let bCalls = await context.provider.calls(name: context.b.name, unit: .gram)
        XCTAssertEqual(aCalls, 1)
        XCTAssertEqual(bCalls, 1)
    }

    func testSelectionInvalidatesOnlyAAndLateAResultCannotOverwrite() async throws {
        let context = try makeContext()
        await start(context)
        let selected = NutritionPipelineV2TestSupport.match("선택 A", id: "SELECTED", kcal: 333)
        XCTAssertTrue(context.coordinator.selectNutrition(candidateID: context.a.id, match: selected))
        let selectedTotal = context.coordinator.total.energyKcal
        XCTAssertEqual(context.coordinator.candidates.first { $0.id == context.a.id }?.nutritionState, .selectedMatch)

        await context.provider.releaseAll()
        await context.coordinator.waitForNutritionResolution()
        XCTAssertEqual(context.coordinator.nutritionResolution(candidateID: context.a.id)?.sourceID, "SELECTED")
        XCTAssertGreaterThanOrEqual(context.coordinator.total.energyKcal, selectedTotal)
        let bCalls = await context.provider.calls(name: context.b.name, unit: .gram)
        let aCalls = await context.provider.calls(name: context.a.name, unit: .gram)
        XCTAssertEqual(bCalls, 1)
        XCTAssertEqual(aCalls, 1)
        assertResolved(context.coordinator, ids: [context.a.id, context.b.id])
    }

    func testManualInvalidatesOnlyAAndBFinishes() async throws {
        let context = try makeContext()
        await start(context)
        var manual = context.coordinator.candidates.first { $0.id == context.a.id }!
        manual.nutrition = NutritionFacts(
            energyKcal: 444, carbohydrateGrams: 40, proteinGrams: 20, fatGrams: 10
        )
        context.coordinator.applyManualCandidate(manual)
        await context.provider.releaseAll()
        await context.coordinator.waitForNutritionResolution()

        XCTAssertEqual(context.coordinator.candidates.first { $0.id == context.a.id }?.nutritionState, .manual)
        XCTAssertEqual(context.coordinator.candidates.first { $0.id == context.b.id }?.nutritionState, .automaticMatch)
        let aCalls = await context.provider.calls(name: context.a.name, unit: .gram)
        let bCalls = await context.provider.calls(name: context.b.name, unit: .gram)
        XCTAssertEqual(aCalls, 1)
        XCTAssertEqual(bCalls, 1)
        XCTAssertEqual(context.coordinator.nutritionResolvingCount, 0)
    }

    func testDeleteAAllowsBToFinishAndLateADoesNotReappear() async throws {
        let context = try makeContext()
        await start(context)
        context.coordinator.deleteCandidate(id: context.a.id)
        await context.provider.releaseAll()
        await context.coordinator.waitForNutritionResolution()

        XCTAssertNil(context.coordinator.candidates.first { $0.id == context.a.id })
        XCTAssertEqual(context.coordinator.candidates.first { $0.id == context.b.id }?.nutritionState, .automaticMatch)
        let bCalls = await context.provider.calls(name: context.b.name, unit: .gram)
        XCTAssertEqual(bCalls, 1)
        XCTAssertEqual(context.coordinator.nutritionResolvingCount, 0)
    }

    func testCancelResolvingEditRestartsOnlyAAndPreservesB() async throws {
        let context = try makeContext()
        await start(context)
        context.coordinator.beginNutritionEditing(candidateID: context.a.id)
        var edited = context.coordinator.candidates.first { $0.id == context.a.id }!
        edited.name = "편집 A"
        edited.searchName = edited.name
        edited.searchTerms = [edited.name]
        context.coordinator.updateCandidate(edited)
        context.coordinator.restoreCandidate(context.a)

        let restoredAttemptRegistered = await NutritionPipelineV2TestSupport.waitUntil {
            await context.coordinator.nutritionRegistrySnapshot().waiters == 3
        }
        XCTAssertTrue(restoredAttemptRegistered)
        await context.provider.releaseAll()
        await context.coordinator.waitForNutritionResolution()
        assertResolved(context.coordinator, ids: [context.a.id, context.b.id])
        XCTAssertEqual(context.coordinator.candidates.first { $0.id == context.a.id }?.name, context.a.name)
        let aCalls = await context.provider.calls(name: context.a.name, unit: .gram)
        let bCalls = await context.provider.calls(name: context.b.name, unit: .gram)
        XCTAssertEqual(aCalls, 1)
        XCTAssertEqual(bCalls, 1)
    }

    func testCancelResolvingPortionEditKeepsExistingAttempts() async throws {
        let context = try makeContext()
        await start(context)
        context.coordinator.beginNutritionEditing(candidateID: context.a.id)
        var edited = context.coordinator.candidates.first { $0.id == context.a.id }!
        edited.portion = portion(180)
        context.coordinator.updateCandidate(edited)
        context.coordinator.restoreCandidate(context.a)

        await context.provider.releaseAll()
        await context.coordinator.waitForNutritionResolution()
        assertResolved(context.coordinator, ids: [context.a.id, context.b.id])
        XCTAssertEqual(
            context.coordinator.candidates.first { $0.id == context.a.id }?.portion,
            context.a.portion
        )
        let aCalls = await context.provider.calls(name: context.a.name, unit: .gram)
        let bCalls = await context.provider.calls(name: context.b.name, unit: .gram)
        XCTAssertEqual(aCalls, 1)
        XCTAssertEqual(bCalls, 1)
    }

    func testTwentyPortionMutationsNeverOrphanBOrDuplicateRemoteCalls() async throws {
        let context = try makeContext()
        await start(context)
        for value in 101...120 {
            var edited = context.coordinator.candidates.first { $0.id == context.a.id }!
            edited.portion = portion(Double(value))
            context.coordinator.updateCandidate(edited)
        }
        await context.provider.releaseAll()
        await context.coordinator.waitForNutritionResolution()

        assertResolved(context.coordinator, ids: [context.a.id, context.b.id])
        let aCalls = await context.provider.calls(name: context.a.name, unit: .gram)
        let bCalls = await context.provider.calls(name: context.b.name, unit: .gram)
        XCTAssertEqual(aCalls, 1)
        XCTAssertEqual(bCalls, 1)
        let registry = await context.coordinator.nutritionRegistrySnapshot()
        XCTAssertEqual(registry, .init(entries: 0, waiters: 0))
    }

    func testResolvedEditCancelRestoresSnapshotWithoutRemoteSearch() async throws {
        let context = try makeContext()
        await start(context)
        await context.provider.releaseAll()
        await context.coordinator.waitForNutritionResolution()
        let callsBefore = await context.provider.calls(name: context.a.name, unit: .gram)
        let originalNutrition = context.coordinator.candidates.first { $0.id == context.a.id }!.nutrition

        context.coordinator.beginNutritionEditing(candidateID: context.a.id)
        var edited = context.coordinator.candidates.first { $0.id == context.a.id }!
        edited.portion = portion(175)
        context.coordinator.updateCandidate(edited)
        context.coordinator.restoreCandidate(context.a)

        XCTAssertEqual(context.coordinator.candidates.first { $0.id == context.a.id }?.nutrition, originalNutrition)
        let callsAfter = await context.provider.calls(name: context.a.name, unit: .gram)
        XCTAssertEqual(callsAfter, callsBefore)
        XCTAssertEqual(context.coordinator.nutritionResolvingCount, 0)
    }

    func testCandidateMutationThenNewGenerationInvalidatesAllOldAttempts() async throws {
        let context = try makeContext()
        await start(context)
        var edited = context.coordinator.candidates.first { $0.id == context.a.id }!
        edited.name = "이전 세대 수정 A"
        edited.searchName = edited.name
        edited.searchTerms = [edited.name]
        context.coordinator.updateCandidate(edited)
        let oldGeneration = context.coordinator.nutritionGenerationID

        let banana = NutritionPipelineV2TestSupport.candidate("바나나", amount: 500)
        context.coordinator.candidates = [banana]
        context.coordinator.startNutritionResolution()
        await context.coordinator.waitForNutritionResolution()
        XCTAssertNotEqual(context.coordinator.nutritionGenerationID, oldGeneration)
        XCTAssertEqual(context.coordinator.candidates.first?.name, "바나나")
        XCTAssertEqual(context.coordinator.candidates.first?.nutritionState, .automaticMatch)
        XCTAssertEqual(context.coordinator.nutritionResolvingCount, 0)
        await context.provider.releaseAll()
        await Task.yield()
        XCTAssertEqual(context.coordinator.candidates.first?.name, "바나나")
    }

    func testScreenCancelInvalidatesWholeGenerationWithoutSaving() async throws {
        let context = try makeContext()
        await start(context)
        context.coordinator.cancel()
        XCTAssertTrue(context.coordinator.candidates.isEmpty)
        XCTAssertEqual(context.coordinator.state, .cancelled)
        let cleaned = await NutritionPipelineV2TestSupport.waitUntil {
            let snapshot = await context.coordinator.nutritionRegistrySnapshot()
            return snapshot.entries == 0 && snapshot.waiters == 0
        }
        XCTAssertTrue(cleaned)
        await context.provider.releaseAll()
    }

    func testThreeCandidatesMutateIndependentlyAndAllBecomeFinal() async throws {
        let a = NutritionPipelineV2TestSupport.candidate("원격 A")
        let b = NutritionPipelineV2TestSupport.candidate("원격 B")
        let c = NutritionPipelineV2TestSupport.candidate("원격 C")
        let provider = CandidateOwnershipProvider()
        let pipeline = NutritionPipelineV2(
            catalog: try LocalNutritionCatalog.bundled(), remoteProvider: provider,
            clock: StubNutritionPipelineClock()
        )
        let coordinator = AnalysisCoordinator(
            image: preparedImage,
            analyzer: CandidateOwnershipAnalyzer(candidates: [a, b, c]),
            repository: nil, nutritionPipeline: pipeline
        )
        coordinator.start()
        let registered = await NutritionPipelineV2TestSupport.waitUntil {
            await provider.snapshot().active == 2
        }
        XCTAssertTrue(registered)
        for (index, id) in [a.id, b.id, c.id].enumerated() {
            var edited = coordinator.candidates.first { $0.id == id }!
            edited.portion = portion(Double(150 + index))
            coordinator.updateCandidate(edited)
        }
        await provider.releaseAll()
        let cStarted = await waitForCalls(provider, name: c.name, unit: .gram, count: 1)
        XCTAssertTrue(cStarted)
        await provider.releaseAll()
        await coordinator.waitForNutritionResolution()
        assertResolved(coordinator, ids: [a.id, b.id, c.id])
        let aCalls = await provider.calls(name: a.name, unit: .gram)
        let bCalls = await provider.calls(name: b.name, unit: .gram)
        let cCalls = await provider.calls(name: c.name, unit: .gram)
        XCTAssertEqual(aCalls, 1)
        XCTAssertEqual(bCalls, 1)
        XCTAssertEqual(cCalls, 1)
    }

    private struct Context {
        let coordinator: AnalysisCoordinator
        let provider: CandidateOwnershipProvider
        let a: FoodCandidate
        let b: FoodCandidate
    }

    private func makeContext() throws -> Context {
        let a = NutritionPipelineV2TestSupport.candidate("원격 A")
        let b = NutritionPipelineV2TestSupport.candidate("원격 B")
        let provider = CandidateOwnershipProvider()
        let pipeline = NutritionPipelineV2(
            catalog: try LocalNutritionCatalog.bundled(), remoteProvider: provider,
            clock: StubNutritionPipelineClock()
        )
        let coordinator = AnalysisCoordinator(
            image: preparedImage,
            analyzer: CandidateOwnershipAnalyzer(candidates: [a, b]),
            repository: nil, nutritionPipeline: pipeline
        )
        return Context(coordinator: coordinator, provider: provider, a: a, b: b)
    }

    private func start(_ context: Context) async {
        context.coordinator.start()
        let started = await NutritionPipelineV2TestSupport.waitUntil {
            await context.provider.snapshot().active == 2
        }
        XCTAssertTrue(started)
        XCTAssertTrue(context.coordinator.hasActiveNutritionAttempt(candidateID: context.a.id))
        XCTAssertTrue(context.coordinator.hasActiveNutritionAttempt(candidateID: context.b.id))
    }

    private func assertResolved(_ coordinator: AnalysisCoordinator, ids: [UUID]) {
        for id in ids {
            XCTAssertEqual(coordinator.nutritionResolution(candidateID: id)?.state, .resolved)
            XCTAssertFalse(coordinator.hasActiveNutritionAttempt(candidateID: id))
        }
        XCTAssertEqual(coordinator.nutritionResolvingCount, 0)
    }

    private func waitForCalls(
        _ provider: CandidateOwnershipProvider,
        name: String,
        unit: PortionUnit,
        count: Int
    ) async -> Bool {
        await NutritionPipelineV2TestSupport.waitUntil {
            await provider.calls(name: name, unit: unit) >= count
        }
    }

    private func portion(_ amount: Double, unit: PortionUnit = .gram) -> PortionEstimate {
        PortionEstimate(
            estimatedAmount: amount, minimumAmount: amount, maximumAmount: amount, unit: unit
        )
    }

    private var preparedImage: PreparedImage {
        PreparedImage(
            jpegData: Data([0xFF, 0xD8, 0xFF, 0xD9]), pixelWidth: 10, pixelHeight: 10,
            byteCount: 4, mimeType: "image/jpeg", preprocessingVersion: "test",
            originalPixelWidth: 10, originalPixelHeight: 10
        )
    }
}

private struct CandidateOwnershipAnalyzer: FoodImageAnalyzer {
    let candidates: [FoodCandidate]
    func analyze(_ image: PreparedImage) async throws -> FoodAnalysisResult {
        FoodAnalysisResult(candidates: candidates)
    }
}

private actor CandidateOwnershipProvider: RemoteNutritionProvider {
    private struct Waiter {
        let request: NutritionResolutionRequest
        let continuation: CheckedContinuation<RemoteNutritionResponse, Error>
    }

    private var callCounts: [String: Int] = [:]
    private var waiters: [UUID: Waiter] = [:]
    private var active = 0
    private var maximumActive = 0

    func search(_ request: NutritionResolutionRequest) async throws -> RemoteNutritionResponse {
        callCounts[key(name: request.name, unit: request.portion.unit), default: 0] += 1
        active += 1
        maximumActive = max(maximumActive, active)
        return try await withCheckedThrowingContinuation { continuation in
            waiters[UUID()] = Waiter(request: request, continuation: continuation)
        }
    }

    func release(name: String, unit: PortionUnit) {
        let targets = waiters.filter {
            $0.value.request.name == name && $0.value.request.portion.unit == unit
        }.map(\.key)
        release(tokens: targets)
    }

    func releaseAll() { release(tokens: Array(waiters.keys)) }

    func calls(name: String, unit: PortionUnit?) -> Int {
        if let unit { return callCounts[key(name: name, unit: unit), default: 0] }
        return PortionUnit.allCases.reduce(0) { $0 + callCounts[key(name: name, unit: $1), default: 0] }
    }

    func snapshot() -> (active: Int, maximumActive: Int, waiters: Int) {
        (active, maximumActive, waiters.count)
    }

    private func release(tokens: [UUID]) {
        for token in tokens {
            guard let waiter = waiters.removeValue(forKey: token) else { continue }
            active -= 1
            let match = NutritionPipelineV2TestSupport.match(
                waiter.request.name, unit: waiter.request.portion.unit, kcal: 200
            )
            waiter.continuation.resume(returning: RemoteNutritionResponse(matches: [
                RemoteNutritionMatch(candidate: match, kind: .exact)
            ]))
        }
    }

    private func key(name: String, unit: PortionUnit) -> String {
        "\(name)|\(unit.rawValue)"
    }
}
