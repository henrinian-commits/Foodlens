import XCTest
@testable import FoodLens

final class MFDSDTOTests: XCTestCase {
    func testOfficialSampleFixtureMatchesLiveJSONContract() throws {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(
            forResource: "MFDSOfficialSample", withExtension: "json"
        ))
        let response = try JSONDecoder().decode(MFDSResponseDTO.self, from: Data(contentsOf: url))

        XCTAssertEqual(response.header.resultCode, "00")
        XCTAssertEqual(response.body.totalCount, 32)
        XCTAssertEqual(response.body.items.count, 1)
        XCTAssertEqual(response.body.items[0].foodCode, "D403-158000000-0001")
        XCTAssertEqual(response.body.items[0].servingSize, "100mL")
    }

    func testNumericStringsProduceCoreNutrition() throws {
        let item = try decodeItem(NutritionTestFixture.item())
        let candidate = try XCTUnwrap(MFDSRecordNormalizer().candidate(from: item))

        XCTAssertEqual(candidate.basis, NutritionBasis(amount: 100, unit: .gram))
        XCTAssertEqual(candidate.nutritionPerBasis.energyKcal, 150)
        XCTAssertEqual(candidate.nutritionPerBasis.carbohydrateGrams, 25)
        XCTAssertEqual(candidate.nutritionPerBasis.proteinGrams, 5)
        XCTAssertEqual(candidate.nutritionPerBasis.fatGrams, 3)
    }

    func testNumericJSONValuesDecodeLossily() throws {
        let item = try decodeItem(NutritionTestFixture.item(
            energy: 150, protein: 5.5, fat: 3, carbohydrate: 25
        ))
        let candidate = try XCTUnwrap(MFDSRecordNormalizer().candidate(from: item))
        XCTAssertEqual(candidate.nutritionPerBasis.proteinGrams, 5.5)
    }

    func testNullAndEmptyOptionalFieldsDoNotFailDTO() throws {
        var dictionary = NutritionTestFixture.item()
        dictionary["MAKER_NM"] = NSNull()
        dictionary["NUTRI_AMOUNT_SERVING"] = ""
        dictionary["FOOD_CAT2_NM"] = NSNull()
        let item = try decodeItem(dictionary)

        XCTAssertEqual(item.makerName, "")
        XCTAssertNotNil(MFDSRecordNormalizer().candidate(from: item))
    }

    func testUnclearOrZeroBasisIsRejected() throws {
        let normalizer = MFDSRecordNormalizer()
        XCTAssertNil(normalizer.candidate(from: try decodeItem(
            NutritionTestFixture.item(basis: "1회 제공량")
        )))
        XCTAssertNil(normalizer.candidate(from: try decodeItem(
            NutritionTestFixture.item(basis: "0g")
        )))
    }

    func testNegativeNaNAndInfinityAreRejected() throws {
        let normalizer = MFDSRecordNormalizer()
        XCTAssertNil(normalizer.candidate(from: try decodeItem(
            NutritionTestFixture.item(energy: "-1")
        )))
        XCTAssertNil(normalizer.candidate(from: try decodeItem(
            NutritionTestFixture.item(protein: "NaN")
        )))
        XCTAssertNil(normalizer.candidate(from: try decodeItem(
            NutritionTestFixture.item(fat: "infinity")
        )))
    }

    func testUnavailableNutritionTokensAreRejected() throws {
        for token in ["-", "N/A", "미량", ""] {
            let item = try decodeItem(NutritionTestFixture.item(carbohydrate: token))
            XCTAssertNil(MFDSRecordNormalizer().candidate(from: item), token)
        }
    }

    func testEnergyKJAndGramUnitConversion() {
        let normalizer = MFDSRecordNormalizer()
        XCTAssertEqual(normalizer.parseEnergy("418.4 kJ")!, 100, accuracy: 0.001)
        XCTAssertEqual(normalizer.parseGrams("2500mg")!, 2.5, accuracy: 0.001)
        XCTAssertEqual(normalizer.parseGrams("500000μg")!, 0.5, accuracy: 0.001)
    }

    func testSwaggerNestedItemShapeAlsoDecodes() throws {
        let data = try JSONSerialization.data(withJSONObject: [
            "header": ["resultCode": "00", "resultMsg": "OK"],
            "body": [
                "items": ["item": NutritionTestFixture.item()],
                "pageNo": "1", "numOfRows": "1", "totalCount": "1"
            ]
        ])
        let response = try JSONDecoder().decode(MFDSResponseDTO.self, from: data)
        XCTAssertEqual(response.body.items.count, 1)
        XCTAssertEqual(response.body.pageNumber, 1)
    }

    private func decodeItem(_ dictionary: [String: Any]) throws -> MFDSFoodDTO {
        try JSONDecoder().decode(
            MFDSResponseDTO.self,
            from: NutritionTestFixture.response(items: [dictionary])
        ).body.items[0]
    }
}
