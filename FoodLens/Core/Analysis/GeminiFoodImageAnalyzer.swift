import Foundation

struct GeminiFoodImageAnalyzer: FoodImageAnalyzer {
    let client: GeminiAPIClient
    let imagePreparer: GeminiImagePayloadPreparer
    let validator: GeminiResponseValidator
    let nutritionResolver: any NutritionResolving

    init(
        client: GeminiAPIClient,
        imagePreparer: GeminiImagePayloadPreparer? = nil,
        validator: GeminiResponseValidator = GeminiResponseValidator(),
        nutritionResolver: any NutritionResolving = SeedNutritionResolver()
    ) {
        self.client = client
        self.imagePreparer = imagePreparer ?? GeminiImagePayloadPreparer(profile: client.configuration.profile)
        self.validator = validator
        self.nutritionResolver = nutritionResolver
    }

    func analyze(_ image: PreparedImage) async throws -> FoodAnalysisResult {
        let requestID = UUID()
        let startedAt = Date()
        let uploadImage: PreparedImage
        do {
            uploadImage = try await imagePreparer.prepare(image)
        } catch is CancellationError {
            await client.recordAnalysisResult(
                requestID: requestID, startedAt: startedAt,
                failureStage: .cancelled, outcome: "image_preparation_cancelled"
            )
            throw GeminiAnalysisError.cancelled
        } catch let error as GeminiAnalysisError {
            await client.recordAnalysisResult(
                requestID: requestID, startedAt: startedAt,
                failureStage: error.failureStage, outcome: "image_preparation_failed"
            )
            throw error
        }

        let response = try await client.analyze(uploadImage, requestID: requestID)
        let validation: GeminiValidationResult
        do {
            validation = try validator.validate(response)
        } catch let error as GeminiAnalysisError {
            await client.recordAnalysisResult(
                requestID: requestID, startedAt: startedAt,
                failureStage: error.failureStage,
                semanticViolation: error.semanticViolation,
                outcome: "semantic_validation_failed"
            )
            throw error
        }

        guard validation.isAnalyzable else {
            let reason = validation.failureReason ?? .unknown
            await client.recordAnalysisResult(
                requestID: requestID, startedAt: startedAt,
                failureStage: .modelNotAnalyzable,
                semanticViolation: validation.firstSemanticViolation,
                modelFailureReason: reason,
                outcome: "model_not_analyzable"
            )
            return FoodAnalysisResult(
                isAnalyzable: false,
                failureReason: reason,
                candidates: [],
                warnings: validation.warnings.map { AnalysisWarning(message: $0) }
            )
        }

        guard !validation.foods.isEmpty else {
            let error: GeminiAnalysisError
            if let violation = validation.firstSemanticViolation ?? validation.rejectedFoods.first?.violation {
                error = .semanticValidation(violation)
            } else {
                error = .emptyCandidates
            }
            await client.recordAnalysisResult(
                requestID: requestID, startedAt: startedAt,
                failureStage: error.failureStage,
                semanticViolation: error.semanticViolation,
                rejectedCandidateCount: validation.rejectedFoods.count,
                outcome: "no_valid_candidates"
            )
            throw error
        }

        var candidates: [FoodCandidate] = []
        var warnings = validation.warnings.map { AnalysisWarning(message: $0) }
        var seedMatches = 0
        var seedMisses = 0
        for food in validation.foods {
            let portion = PortionEstimate(
                estimatedAmount: food.estimated,
                minimumAmount: food.minimum,
                maximumAmount: food.maximum,
                unit: food.unit,
                count: food.count,
                servingDescription: "사진 추정"
            )
            let resolved = nutritionResolver.resolve(
                name: food.nameKo,
                searchTerms: food.searchTermsKo,
                portion: portion
            )
            if resolved == nil { seedMisses += 1 } else { seedMatches += 1 }
            let review = reviewState(for: food)
            let candidate = FoodCandidate(
                name: food.nameKo,
                searchName: food.searchTermsKo.first ?? food.nameKo,
                searchTerms: food.searchTermsKo,
                category: food.foodClass,
                preparation: food.cookingMethods.joined(separator: ", "),
                majorIngredients: food.majorIngredients,
                portion: portion,
                nutrition: resolved?.nutrition ?? .zero,
                nutritionSource: resolved?.source ?? .manual,
                nutritionState: resolved == nil ? .idle : .automaticMatch,
                position: food.position,
                confidence: food.confidence,
                needsFoodReview: review.food,
                needsPortionReview: review.portion
            )
            candidates.append(candidate)

            for question in food.questions {
                warnings.append(AnalysisWarning(candidateID: candidate.id, message: question))
            }
        }

        if !validation.rejectedFoods.isEmpty {
            warnings.append(AnalysisWarning(
                message: "일부 음식 후보는 값이 올바르지 않아 결과에서 제외했어요."
            ))
        }
        let semanticViolation = validation.firstSemanticViolation
        await client.recordAnalysisResult(
            requestID: requestID, startedAt: startedAt,
            failureStage: semanticViolation == nil ? nil : .semanticValidation,
            semanticViolation: semanticViolation,
            acceptedCandidateCount: candidates.count,
            rejectedCandidateCount: validation.rejectedFoods.count,
            seedMatchCount: seedMatches,
            seedMissCount: seedMisses,
            outcome: warnings.isEmpty ? "analysis_success" : "analysis_partial_success"
        )
        if seedMisses > 0 {
            await client.recordAnalysisResult(
                requestID: requestID, startedAt: startedAt,
                failureStage: .nutritionResolution,
                acceptedCandidateCount: candidates.count,
                rejectedCandidateCount: validation.rejectedFoods.count,
                seedMatchCount: seedMatches,
                seedMissCount: seedMisses,
                outcome: "nutrition_resolution_partial"
            )
        }
        return FoodAnalysisResult(candidates: candidates, warnings: warnings)
    }

    private func reviewState(for food: GeminiValidatedFood) -> (food: Bool, portion: Bool) {
        let portionKeywords = ["양", "중량", "무게", "그램", "g", "ml", "개", "인분", "공기", "컵"]
        let hasPortionQuestion = food.questions.contains { question in
            let lowered = question.lowercased()
            return portionKeywords.contains { lowered.contains($0) }
        }
        let hasFoodQuestion = !food.questions.isEmpty && !hasPortionQuestion
        let lowConfidence = food.confidence < 0.45
        let modelReviewAtLowConfidence = food.requiresConfirmation && food.confidence < 0.75
        return (
            food: lowConfidence || hasFoodQuestion || modelReviewAtLowConfidence,
            portion: hasPortionQuestion
        )
    }
}

struct UnavailableFoodImageAnalyzer: FoodImageAnalyzer {
    let error: GeminiAnalysisError

    func analyze(_ image: PreparedImage) async throws -> FoodAnalysisResult {
        throw error
    }
}

private extension GeminiAnalysisError {
    var semanticViolation: GeminiSemanticViolation? {
        guard case .semanticValidation(let violation) = self else { return nil }
        return violation
    }
}
