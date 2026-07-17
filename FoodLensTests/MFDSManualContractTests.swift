import XCTest
@testable import FoodLens

final class MFDSManualContractTests: XCTestCase {
    func testOfficialAPIContractWhenExplicitlyEnabled() async throws {
        guard ProcessInfo.processInfo.environment["FOODLENS_RUN_MFDS_CONTRACT"] == "1" else {
            throw XCTSkip("Set FOODLENS_RUN_MFDS_CONTRACT=1 for manual live contract checks.")
        }

        let repository = MFDSNutritionRepository(configuration: try MFDSConfiguration.debug())
        let terms = ["비빔막국수", "피자", "라구 파스타", "흰밥", "흰쌀밥", "김치"]

        for (index, term) in terms.enumerated() {
            let result = try await repository.search(NutritionSearchQuery(
                name: term,
                portion: PortionEstimate(
                    estimatedAmount: 100,
                    minimumAmount: 100,
                    maximumAmount: 100,
                    unit: .gram
                )
            ))
            let top = result.candidates.first
            XCTAssertFalse(result.candidates.isEmpty, "Live contract query \(index + 1) returned no usable rows")
            XCTAssertNotNil(top?.basis)
            XCTAssertNotNil(top?.nutritionPerBasis)
            print(
                "MFDS_CONTRACT query_index=\(index + 1) candidates=\(result.candidates.count) "
                + "top_name=\(top?.foodName ?? "none") basis=\(top?.basis.displayText ?? "none") "
                + "nutrition_present=\(top != nil) scores="
                + result.candidates.map { "\($0.foodName):\($0.score)" }.joined(separator: ",")
            )
        }
    }
}
