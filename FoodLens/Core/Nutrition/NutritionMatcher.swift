import Foundation

enum NutritionMatchRisk: String, Equatable, Sendable {
    case low
    case medium
    case high
}

struct NutritionMatchPolicy: Equatable, Sendable {
    let lowRiskThreshold: Int
    let lowRiskLead: Int
    let mediumRiskThreshold: Int
    let mediumRiskLead: Int
    let maximumCandidates: Int

    static let standard = NutritionMatchPolicy(
        lowRiskThreshold: 80,
        lowRiskLead: 10,
        mediumRiskThreshold: 105,
        mediumRiskLead: 15,
        maximumCandidates: 5
    )
}

struct NutritionMatcher: Sendable {
    let normalizer: NutritionNormalizer
    let policy: NutritionMatchPolicy
    let scorer: NutritionCandidateScorer

    init(
        normalizer: NutritionNormalizer = NutritionNormalizer(),
        policy: NutritionMatchPolicy = .standard,
        scoring: NutritionScoringPolicy = .standard
    ) {
        self.normalizer = normalizer
        self.policy = policy
        scorer = NutritionCandidateScorer(normalizer: normalizer, policy: scoring)
    }

    func match(
        query: NutritionSearchQuery,
        candidates: [NutritionMatchCandidate]
    ) -> NutritionSearchResult {
        let intent = normalizer.intent(for: query)
        let ranked = candidates
            .map { scorer.score($0, for: intent) }
            .filter(isRelevant)
            .sorted { lhs, rhs in
                if lhs.score == rhs.score { return lhs.foodName < rhs.foodName }
                return lhs.score > rhs.score
            }
        let visible = Array(ranked.prefix(policy.maximumCandidates))
        guard let first = visible.first else {
            return NutritionSearchResult(
                disposition: .notFound,
                selected: nil,
                candidates: [],
                autoSelectReason: .noCandidates,
                risk: .high
            )
        }

        let risk = risk(for: intent, first: first, candidates: visible)
        let lead = first.score - (visible.dropFirst().first?.score ?? 0)
        let hasExactIdentity = first.scoreComponents.contains {
            $0.name == "exactName" || $0.name == "exactAlias"
        }
        let complete = first.missingModifiers.isEmpty
            && first.conflictingModifiers.isEmpty
            && !first.scoreComponents.contains {
                $0.name == "missingCooking" || $0.name == "conflictingCooking"
            }
            && first.querySpecificity != .genericFallback
            && first.basis.unit == intent.unit

        if risk == .low,
           hasExactIdentity,
           first.score >= policy.lowRiskThreshold,
           lead >= policy.lowRiskLead {
            return automatic(first, visible, reason: .mfdsExactName, risk: risk)
        }
        if risk == .medium,
           complete,
           first.score >= policy.mediumRiskThreshold,
           lead >= policy.mediumRiskLead {
            return automatic(first, visible, reason: .mediumRiskScore, risk: risk)
        }

        return NutritionSearchResult(
            disposition: .selectionRequired,
            selected: nil,
            candidates: visible,
            autoSelectReason: selectionReason(intent: intent, first: first, lead: lead, risk: risk),
            risk: risk
        )
    }

    private func risk(
        for intent: NutritionSearchIntent,
        first: NutritionMatchCandidate,
        candidates: [NutritionMatchCandidate]
    ) -> NutritionMatchRisk {
        if first.querySpecificity == .genericFallback
            || intent.specificity == .generic
            || intent.specificity == .product
            || intent.modifierTokens.count >= 2
            || !first.missingModifiers.isEmpty
            || !first.conflictingModifiers.isEmpty {
            return .high
        }
        let nearTopDiversity = candidates.dropFirst().contains {
            first.score - $0.score < policy.mediumRiskLead
                && $0.normalizedSourceName != first.normalizedSourceName
        }
        if intent.isHierarchyParent && nearTopDiversity { return .high }
        if nearTopDiversity { return .medium }
        if intent.specificity == .composite || !intent.cookingMethodTokens.isEmpty { return .medium }
        return .low
    }

    private func selectionReason(
        intent: NutritionSearchIntent,
        first: NutritionMatchCandidate,
        lead: Int,
        risk: NutritionMatchRisk
    ) -> NutritionAutoSelectReason {
        if first.querySpecificity == .genericFallback { return .genericFallback }
        if !first.missingModifiers.isEmpty { return .missingModifiers }
        if !first.conflictingModifiers.isEmpty { return .conflictingModifiers }
        if risk == .high, intent.isHierarchyParent { return .broadFood }
        if risk == .high { return .highRisk }
        if first.score < (risk == .medium ? policy.mediumRiskThreshold : policy.lowRiskThreshold) {
            return .insufficientScore
        }
        return lead < (risk == .medium ? policy.mediumRiskLead : policy.lowRiskLead)
            ? .insufficientLead : .notEvaluated
    }

    private func automatic(
        _ selected: NutritionMatchCandidate,
        _ candidates: [NutritionMatchCandidate],
        reason: NutritionAutoSelectReason,
        risk: NutritionMatchRisk
    ) -> NutritionSearchResult {
        NutritionSearchResult(
            disposition: .automatic,
            selected: selected,
            candidates: candidates,
            autoSelectReason: reason,
            risk: risk
        )
    }

    private func isRelevant(_ candidate: NutritionMatchCandidate) -> Bool {
        candidate.scoreComponents.contains { $0.name == "coreName" }
            || candidate.scoreComponents.contains {
                $0.name == "exactName" || $0.name == "exactAlias"
            }
    }
}
