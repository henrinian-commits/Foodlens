import Foundation

@MainActor
extension AnalysisNutritionV2Adapter {
    func beginEditing(candidateID: UUID) {
        guard let candidate = candidates[candidateID] else { return }
        editSnapshots[candidateID] = EditSnapshot(
            candidate: candidate,
            searchRevision: searchRevisions[candidateID, default: 0],
            portionRevision: portionRevisions[candidateID, default: 0],
            resolution: resolutions[candidateID],
            wasResolving: resolutions[candidateID]?.state == .resolving,
            attemptID: candidateAttemptIDs[candidateID]
        )
    }

    func restoreEditedCandidate(candidateID: UUID) {
        guard let snapshot = editSnapshots.removeValue(forKey: candidateID) else { return }
        if candidates[candidateID] == snapshot.candidate,
           candidateAttemptIDs[candidateID] == snapshot.attemptID {
            notifyAndAssert()
            return
        }
        if snapshot.wasResolving,
           candidateAttemptIDs[candidateID] == snapshot.attemptID,
           activeAttempts[candidateID]?.id == snapshot.attemptID,
           let currentResolution = resolutions[candidateID] {
            candidates[candidateID] = snapshot.candidate
            searchRevisions[candidateID] = snapshot.searchRevision
            portionRevisions[candidateID] = snapshot.portionRevision
            resolutions[candidateID] = rebased(
                currentResolution, candidate: snapshot.candidate,
                runID: currentResolution.runID, revision: snapshot.searchRevision
            )
            notifyAndAssert()
            return
        }
        invalidateCandidateAttempt(candidateID: candidateID)
        candidates[candidateID] = snapshot.candidate
        searchRevisions[candidateID] = max(
            searchRevisions[candidateID, default: 0], snapshot.searchRevision
        ) + 1
        portionRevisions[candidateID] = snapshot.portionRevision
        if snapshot.wasResolving || snapshot.resolution?.state == .unresolved {
            beginCandidateResolution(snapshot.candidate)
        } else if let resolution = snapshot.resolution {
            let run = UUID()
            candidateAttemptIDs[candidateID] = UUID()
            resolutions[candidateID] = rebased(
                resolution, candidate: snapshot.candidate, runID: run,
                revision: searchRevisions[candidateID, default: 0]
            )
            notifyAndAssert()
        } else {
            beginCandidateResolution(snapshot.candidate)
        }
    }

    func retry(candidateID: UUID, searchTerm: String? = nil) {
        guard var candidate = candidates[candidateID] else { return }
        if let term = searchTerm?.trimmingCharacters(in: .whitespacesAndNewlines),
           !term.isEmpty {
            candidate.searchName = term
            candidate.searchTerms = [term]
        }
        if let current = candidates[candidateID],
           activeAttempts[candidateID] != nil,
           request(for: current).remoteIdentity == request(for: candidate).remoteIdentity,
           current.portion.unit == candidate.portion.unit {
            return
        }
        resolveCandidate(candidate)
    }

    func retryUsingCoreFood(candidateID: UUID) {
        guard let candidate = candidates[candidateID] else { return }
        let query = NutritionSearchQuery(
            candidateID: candidate.id, originalName: candidate.originalName,
            name: candidate.name, searchTerms: candidate.searchTerms,
            category: candidate.category, preparation: candidate.preparation,
            majorIngredients: candidate.majorIngredients, portion: candidate.portion
        )
        guard let term = NutritionNormalizer().intent(for: query).genericFallbackTerm else { return }
        retry(candidateID: candidateID, searchTerm: term)
    }

    @discardableResult
    func select(candidateID: UUID, match: NutritionMatchCandidate) -> Bool {
        guard let candidate = candidates[candidateID] else { return false }
        invalidateCandidateAttempt(candidateID: candidateID)
        let run = UUID()
        candidateAttemptIDs[candidateID] = UUID()
        do {
            let calculated = try NutritionCalculator().calculate(candidate: match, portion: candidate.portion)
            resolutions[candidateID] = CandidateNutritionResolution(
                request: request(for: candidate, runID: run), state: .resolved,
                calculatedNutrition: calculated,
                sourceMetadata: sourceMetadata(
                    match: match, method: .userSelected,
                    matchedQuery: match.matchedQuery.isEmpty ? candidate.name : match.matchedQuery
                ),
                candidates: [match], missingModifiers: match.missingModifiers
            )
            editSnapshots.removeValue(forKey: candidateID)
            notifyAndAssert()
            return true
        } catch NutritionScalingError.unitMismatch {
            resolutions[candidateID] = CandidateNutritionResolution(
                request: request(for: candidate, runID: run), state: .unitMismatch,
                candidates: [match]
            )
        } catch {
            resolutions[candidateID] = failure(
                candidate, runID: run, kind: .invalidInput, code: "invalid_selection"
            )
        }
        notifyAndAssert()
        return false
    }

    @discardableResult
    func applyManual(candidate: FoodCandidate, nutrition: NutritionFacts) -> Bool {
        let values = [nutrition.energyKcal, nutrition.carbohydrateGrams,
                      nutrition.proteinGrams, nutrition.fatGrams]
        guard values.allSatisfy({ $0.isFinite && $0 >= 0 }),
              candidate.portion.estimatedAmount > 0 else { return false }
        if candidates[candidate.id] == nil {
            searchRevisions[candidate.id] = 0
            portionRevisions[candidate.id] = 0
        }
        candidates[candidate.id] = candidate
        invalidateCandidateAttempt(candidateID: candidate.id)
        let run = UUID()
        candidateAttemptIDs[candidate.id] = UUID()
        let basis = NutritionBasis(amount: candidate.portion.estimatedAmount, unit: candidate.portion.unit)
        let match = NutritionMatchCandidate(
            id: "", foodName: candidate.name, representativeName: candidate.name,
            category: candidate.category, dataGroup: "manual", dataClass: "manual",
            makerName: "", sourceName: "직접 입력", sourceCode: "manual", basis: basis,
            nutritionPerBasis: nutrition, servingReference: "", foodWeight: "",
            dataDate: "manual-v1", score: 0, reasons: []
        )
        do {
            let calculated = try NutritionCalculator().calculate(candidate: match, portion: candidate.portion)
            let metadata = NutritionV2SourceMetadata(
                sourceKind: .manual, sourceID: "", officialFoodName: candidate.name,
                sourceDisplayName: "직접 입력", basis: basis, basisNutrition: nutrition,
                matchedQuery: candidate.name, canonicalID: nil, resolutionMethod: .manual,
                resolvedAt: Date(), dataVersion: "manual-v1"
            )
            resolutions[candidate.id] = CandidateNutritionResolution(
                request: request(for: candidate, runID: run), state: .resolved,
                calculatedNutrition: calculated, sourceMetadata: metadata
            )
            editSnapshots.removeValue(forKey: candidate.id)
            notifyAndAssert()
            return true
        } catch {
            resolutions[candidate.id] = failure(
                candidate, runID: run, kind: .invalidInput, code: "invalid_manual_input"
            )
            notifyAndAssert()
            return false
        }
    }

    func updatePortion(candidate updated: FoodCandidate) {
        guard candidates[updated.id] != nil else { return }
        candidates[updated.id] = updated
        portionRevisions[updated.id, default: 0] += 1
        guard let previous = resolutions[updated.id] else {
            beginCandidateResolution(updated)
            return
        }
        if previous.state == .resolving {
            resolutions[updated.id] = rebased(
                previous, candidate: updated, runID: previous.runID,
                revision: searchRevisions[updated.id, default: 0]
            )
            notifyAndAssert()
            return
        }
        guard previous.state == .resolved, let metadata = previous.sourceMetadata else {
            resolutions[updated.id] = rebased(
                previous, candidate: updated, runID: previous.runID,
                revision: searchRevisions[updated.id, default: 0]
            )
            notifyAndAssert()
            return
        }
        resolutions[updated.id] = recalculated(
            previous, candidate: updated, metadata: metadata, runID: previous.runID
        )
        notifyAndAssert()
    }

    func delete(candidateID: UUID) {
        invalidateCandidateAttempt(candidateID: candidateID)
        candidates.removeValue(forKey: candidateID)
        searchRevisions.removeValue(forKey: candidateID)
        portionRevisions.removeValue(forKey: candidateID)
        resolutions.removeValue(forKey: candidateID)
        candidateAttemptIDs.removeValue(forKey: candidateID)
        editSnapshots.removeValue(forKey: candidateID)
        notifyAndAssert()
    }

    func invalidateCandidateAttempt(candidateID: UUID) {
        candidateAttemptIDs[candidateID] = UUID()
        activeAttempts.removeValue(forKey: candidateID)
        if let handle = candidateHandles.removeValue(forKey: candidateID) {
            handle.task.cancel()
            Task { [pipeline] in
                await pipeline.cancelInFlight(generationID: handle.generationID, runID: handle.runID)
            }
        }
    }

    func invalidateGenerationHandles() {
        let handles = activeTaskHandles(includeUnowned: true)
        for handle in handles {
            handle.task.cancel()
            Task { [pipeline] in
                await pipeline.cancelInFlight(generationID: handle.generationID, runID: handle.runID)
            }
        }
        initialBatchHandle = nil
        candidateHandles.removeAll(keepingCapacity: true)
        activeAttempts.removeAll(keepingCapacity: true)
    }
}
