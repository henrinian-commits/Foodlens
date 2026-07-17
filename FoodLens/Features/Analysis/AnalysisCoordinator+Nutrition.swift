import Foundation

@MainActor
extension AnalysisCoordinator {
    func searchNutrition(
        candidateID: UUID,
        searchTerm: String? = nil,
        querySpecificity: NutritionQuerySpecificity? = nil
    ) {
        guard let index = candidates.firstIndex(where: { $0.id == candidateID }) else { return }
        nutritionTasks[candidateID]?.cancel()
        let searchID = UUID()
        nutritionSearchIDs[candidateID] = searchID
        let source = candidates[index]
        candidates[index].nutritionState = .searching
        candidates[index].nutritionErrorMessage = nil
        candidates[index].nutritionMatches = []
        refreshReadyState()
        recordUIUpdate(candidateID: candidateID, reason: "search_started", uiState: "searching")

        let trimmedTerm = searchTerm?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        let query = NutritionSearchQuery(
            candidateID: candidateID,
            originalName: source.originalName,
            name: trimmedTerm ?? source.name,
            searchTerms: trimmedTerm.map { [$0] } ?? source.searchTerms,
            category: source.category,
            preparation: source.preparation,
            majorIngredients: source.majorIngredients,
            forcedQuerySpecificity: querySpecificity,
            portion: source.portion
        )
        nutritionTasks[candidateID] = Task { [weak self] in
            guard let self else { return }
            defer { finishNutritionSearch(candidateID: candidateID, searchID: searchID) }
            do {
                let result = try await nutritionRepository.search(query)
                try Task.checkCancellation()
                applyNutritionSearch(result, candidateID: candidateID)
            } catch is CancellationError {
                return
            } catch let error as MFDSAnalysisError {
                guard !Task.isCancelled else { return }
                markNutritionUnavailable(
                    candidateID: candidateID,
                    error: error,
                    message: error.userMessage,
                    fallback: source
                )
            } catch {
                guard !Task.isCancelled else { return }
                markNutritionUnavailable(
                    candidateID: candidateID,
                    error: nil,
                    message: "영양정보 서버에 연결하지 못했어요. 다시 검색해 주세요.",
                    fallback: source
                )
            }
        }
    }

    func searchNutritionUsingCoreFood(candidateID: UUID) {
        guard let candidate = candidates.first(where: { $0.id == candidateID }) else { return }
        let query = NutritionSearchQuery(
            candidateID: candidateID,
            originalName: candidate.originalName,
            name: candidate.name,
            searchTerms: candidate.searchTerms,
            category: candidate.category,
            preparation: candidate.preparation,
            majorIngredients: candidate.majorIngredients,
            portion: candidate.portion
        )
        guard let coreTerm = NutritionNormalizer().intent(for: query).genericFallbackTerm else { return }
        searchNutrition(candidateID: candidateID, searchTerm: coreTerm, querySpecificity: .genericFallback)
    }

    func selectNutrition(candidateID: UUID, match: NutritionMatchCandidate) -> Bool {
        applyNutrition(
            match,
            candidateID: candidateID,
            selectionKind: .user,
            autoSelectReason: "user_selected"
        )
    }

    func restoreCandidate(_ candidate: FoodCandidate) {
        nutritionTasks[candidate.id]?.cancel()
        nutritionTasks[candidate.id] = nil
        nutritionSearchIDs[candidate.id] = nil
        guard let index = candidates.firstIndex(where: { $0.id == candidate.id }) else { return }
        candidates[index] = candidate
        invalidCandidateIDs.remove(candidate.id)
        refreshReadyState()
        recordUIUpdate(candidateID: candidate.id, reason: "selection_cancelled", uiState: "restored")
    }

    func startNutritionSearches() {
        for candidate in candidates where candidate.nutritionState == .idle
            || (candidate.nutritionSource == .seed && candidate.nutritionMetadata == nil) {
            recordUIUpdate(candidateID: candidate.id, reason: "gemini_received", uiState: "received")
            searchNutrition(candidateID: candidate.id)
        }
    }

    private func applyNutritionSearch(_ result: NutritionSearchResult, candidateID: UUID) {
        switch result.disposition {
        case .automatic:
            guard let selected = result.selected else {
                markNutritionNotFound(candidateID: candidateID)
                return
            }
            if !applyNutrition(
                selected,
                candidateID: candidateID,
                selectionKind: .automatic,
                autoSelectReason: result.autoSelectReason.rawValue
            ) {
                markUnitMismatch(
                    candidateID: candidateID,
                    matches: result.candidates,
                    reason: "calculation_unit_mismatch"
                )
            }
        case .selectionRequired:
            let compatible = result.candidates.filter { candidate in
                guard let food = candidates.first(where: { $0.id == candidateID }) else { return false }
                return candidate.basis.unit == food.portion.unit
            }
            if compatible.isEmpty, !result.candidates.isEmpty {
                markUnitMismatch(
                    candidateID: candidateID,
                    matches: result.candidates,
                    reason: "all_candidates_unit_mismatch"
                )
            } else if let index = candidates.firstIndex(where: { $0.id == candidateID }) {
                candidates[index].nutritionState = compatible.isEmpty ? .notFound : .needsSelection
                candidates[index].nutritionMatches = Array(compatible.prefix(5))
                refreshReadyState()
                recordUIUpdate(
                    candidateID: candidateID,
                    reason: result.autoSelectReason.rawValue,
                    uiState: "selection_required"
                )
            }
        case .notFound:
            markNutritionNotFound(
                candidateID: candidateID,
                reason: result.autoSelectReason.rawValue
            )
        }
    }

    @discardableResult
    private func applyNutrition(
        _ match: NutritionMatchCandidate,
        candidateID: UUID,
        selectionKind: NutritionSelectionKind,
        autoSelectReason: String
    ) -> Bool {
        guard let index = candidates.firstIndex(where: { $0.id == candidateID }) else { return false }
        do {
            let calculated = try nutritionCalculator.calculate(candidate: match, portion: candidates[index].portion)
            candidates[index].nutrition = calculated.estimated
            candidates[index].nutritionSource = match.sourceCode == "seed" ? .seed : .mfds
            candidates[index].nutritionState = selectionKind == .automatic ? .automaticMatch : .selectedMatch
            candidates[index].nutritionMatches = [match]
            candidates[index].nutritionErrorMessage = nil
            candidates[index].nutritionMetadata = NutritionSourceMetadata(
                referenceID: match.id,
                sourceName: match.sourceName,
                foodName: match.foodName,
                basis: match.basis,
                selectionKind: selectionKind
            )
            if selectionKind == .user { candidates[index].isUserEdited = true }
            invalidCandidateIDs.remove(candidateID)
            refreshReadyState()
            recordUIUpdate(
                candidateID: candidateID,
                reason: autoSelectReason,
                uiState: "nutrition_applied"
            )
            return true
        } catch {
            return false
        }
    }

    private func markNutritionNotFound(candidateID: UUID, reason: String = "no_candidates") {
        guard let index = candidates.firstIndex(where: { $0.id == candidateID }) else { return }
        candidates[index].nutritionState = .notFound
        candidates[index].nutritionMatches = []
        refreshReadyState()
        recordUIUpdate(candidateID: candidateID, reason: reason, uiState: "not_found")
    }

    private func markUnitMismatch(
        candidateID: UUID,
        matches: [NutritionMatchCandidate],
        reason: String
    ) {
        guard let index = candidates.firstIndex(where: { $0.id == candidateID }) else { return }
        candidates[index].nutritionState = .unitMismatch
        candidates[index].nutritionMatches = Array(matches.prefix(5))
        refreshReadyState()
        recordUIUpdate(candidateID: candidateID, reason: reason, uiState: "unit_mismatch")
    }

    private func markNutritionUnavailable(
        candidateID: UUID,
        error: MFDSAnalysisError?,
        message: String,
        fallback: FoodCandidate
    ) {
        guard let index = candidates.firstIndex(where: { $0.id == candidateID }) else { return }
        if fallback.nutritionState.isResolved, fallback.nutrition != .zero {
            candidates[index].nutrition = fallback.nutrition
            candidates[index].nutritionSource = fallback.nutritionSource
            candidates[index].nutritionState = fallback.nutritionState
            candidates[index].nutritionMatches = fallback.nutritionMatches
            candidates[index].nutritionMetadata = fallback.nutritionMetadata
            candidates[index].nutritionErrorMessage = nil
        } else {
            candidates[index].nutritionState = isConfigurationError(error) ? .configurationError : .networkError
            candidates[index].nutritionErrorMessage = message
        }
        refreshReadyState()
        recordUIUpdate(
            candidateID: candidateID,
            reason: "repository_error",
            uiState: candidates[index].nutritionState.isResolved ? "fallback_preserved" : candidates[index].nutritionState.rawValue
        )
    }

    func refreshReadyState() {
        guard state == .ready || state == .partial else { return }
        state = candidates.allSatisfy { $0.validationMessage == nil } && warnings.isEmpty ? .ready : .partial
    }

    func cancelNutritionTasks() {
        nutritionTasks.values.forEach { $0.cancel() }
        nutritionTasks.removeAll()
        nutritionSearchIDs.removeAll()
        for index in candidates.indices where candidates[index].nutritionState == .searching {
            candidates[index].nutritionState = .idle
        }
        refreshReadyState()
    }

    private func recordUIUpdate(candidateID: UUID, reason: String, uiState: String) {
        guard let candidate = candidates.first(where: { $0.id == candidateID }) else { return }
        let event = NutritionResolutionLogEvent(
            candidateID: candidateID.uuidString.lowercased(),
            originalName: candidate.originalName,
            normalizedName: NutritionNormalizer().normalize(candidate.name).comparisonKey,
            source: .ui,
            candidateCount: candidate.nutritionMatches.count,
            topCandidates: candidate.nutritionMatches.prefix(3).map { "\($0.foodName):\($0.score)" },
            autoSelect: candidate.nutritionState == .automaticMatch
                && candidate.nutritionMetadata?.selectionKind == .automatic,
            autoSelectReason: reason,
            nutritionResolution: candidate.nutritionState.rawValue,
            uiUpdateState: uiState
        )
        Task { await nutritionResolutionLogger.record(event) }
    }

    private func finishNutritionSearch(candidateID: UUID, searchID: UUID) {
        guard nutritionSearchIDs[candidateID] == searchID else { return }
        nutritionSearchIDs[candidateID] = nil
        nutritionTasks[candidateID] = nil
        if let index = candidates.firstIndex(where: { $0.id == candidateID }),
           candidates[index].nutritionState == .searching {
            candidates[index].nutritionState = .idle
            refreshReadyState()
            recordUIUpdate(candidateID: candidateID, reason: "search_cancelled", uiState: "idle")
        }
    }

    private func isConfigurationError(_ error: MFDSAnalysisError?) -> Bool {
        guard let error else { return false }
        switch error {
        case .missingAPIKey, .invalidConfiguration, .authentication:
            return true
        default:
            return false
        }
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
