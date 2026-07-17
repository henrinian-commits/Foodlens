import Foundation

struct MFDSResponseDTO: Decodable, Sendable {
    struct Header: Decodable, Sendable {
        let resultCode: String
        let resultMessage: String

        enum CodingKeys: String, CodingKey {
            case resultCode
            case resultMessage = "resultMsg"
        }
    }

    struct Body: Decodable, Sendable {
        let items: [MFDSFoodDTO]
        let pageNumber: Int
        let rowsPerPage: Int
        let totalCount: Int

        enum CodingKeys: String, CodingKey {
            case items
            case pageNumber = "pageNo"
            case rowsPerPage = "numOfRows"
            case totalCount
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            if let direct = try? container.decode([MFDSFoodDTO].self, forKey: .items) {
                items = direct
            } else if let nested = try? container.decode(MFDSNestedItems.self, forKey: .items) {
                items = nested.items
            } else {
                items = []
            }
            pageNumber = container.lossyInt(forKey: .pageNumber) ?? 1
            rowsPerPage = container.lossyInt(forKey: .rowsPerPage) ?? items.count
            totalCount = container.lossyInt(forKey: .totalCount) ?? items.count
        }
    }

    let header: Header
    let body: Body
}

private struct MFDSNestedItems: Decodable {
    let items: [MFDSFoodDTO]

    enum CodingKeys: String, CodingKey { case item }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if let many = try? container.decode([MFDSFoodDTO].self, forKey: .item) {
            items = many
        } else if let one = try? container.decode(MFDSFoodDTO.self, forKey: .item) {
            items = [one]
        } else {
            items = []
        }
    }
}

struct MFDSFoodDTO: Decodable, Equatable, Sendable {
    let foodCode: String
    let foodName: String
    let dataGroupCode: String
    let dataGroupName: String
    let dataClassName: String
    let category1: String
    let category2: String
    let category3: String
    let category4: String
    let representativeName: String
    let servingSize: String
    let energy: String
    let protein: String
    let fat: String
    let carbohydrate: String
    let sourceName: String
    let sourceCode: String
    let servingReference: String
    let foodWeight: String
    let dishServing: String
    let itemReportNumber: String
    let makerName: String
    let creationMethod: String
    let researchDate: String
    let updateDate: String

    enum CodingKeys: String, CodingKey {
        case foodCode = "FOOD_CD"
        case foodName = "FOOD_NM_KR"
        case dataGroupCode = "DB_GRP_CM"
        case dataGroupName = "DB_GRP_NM"
        case dataClassName = "DB_CLASS_NM"
        case category1 = "FOOD_CAT1_NM"
        case category2 = "FOOD_CAT2_NM"
        case category3 = "FOOD_CAT3_NM"
        case category4 = "FOOD_CAT4_NM"
        case representativeName = "FOOD_REF_NM"
        case servingSize = "SERVING_SIZE"
        case energy = "AMT_NUM1"
        case protein = "AMT_NUM3"
        case fat = "AMT_NUM4"
        case carbohydrate = "AMT_NUM6"
        case sourceName = "SUB_REF_NAME"
        case sourceCode = "SUB_REF_CM"
        case servingReference = "NUTRI_AMOUNT_SERVING"
        case foodWeight = "Z10500"
        case dishServing = "DISH_ONE_SERVING"
        case itemReportNumber = "ITEM_REPORT_NO"
        case makerName = "MAKER_NM"
        case creationMethod = "CRT_MTH_NM"
        case researchDate = "RESEARCH_YMD"
        case updateDate = "UPDATE_DATE"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        foodCode = container.lossyString(forKey: .foodCode)
        foodName = container.lossyString(forKey: .foodName)
        dataGroupCode = container.lossyString(forKey: .dataGroupCode)
        dataGroupName = container.lossyString(forKey: .dataGroupName)
        dataClassName = container.lossyString(forKey: .dataClassName)
        category1 = container.lossyString(forKey: .category1)
        category2 = container.lossyString(forKey: .category2)
        category3 = container.lossyString(forKey: .category3)
        category4 = container.lossyString(forKey: .category4)
        representativeName = container.lossyString(forKey: .representativeName)
        servingSize = container.lossyString(forKey: .servingSize)
        energy = container.lossyString(forKey: .energy)
        protein = container.lossyString(forKey: .protein)
        fat = container.lossyString(forKey: .fat)
        carbohydrate = container.lossyString(forKey: .carbohydrate)
        sourceName = container.lossyString(forKey: .sourceName)
        sourceCode = container.lossyString(forKey: .sourceCode)
        servingReference = container.lossyString(forKey: .servingReference)
        foodWeight = container.lossyString(forKey: .foodWeight)
        dishServing = container.lossyString(forKey: .dishServing)
        itemReportNumber = container.lossyString(forKey: .itemReportNumber)
        makerName = container.lossyString(forKey: .makerName)
        creationMethod = container.lossyString(forKey: .creationMethod)
        researchDate = container.lossyString(forKey: .researchDate)
        updateDate = container.lossyString(forKey: .updateDate)
    }
}

private extension KeyedDecodingContainer {
    func lossyString(forKey key: Key) -> String {
        if let value = try? decode(String.self, forKey: key) { return value }
        if let value = try? decode(Double.self, forKey: key) { return String(value) }
        if let value = try? decode(Int.self, forKey: key) { return String(value) }
        return ""
    }

    func lossyInt(forKey key: Key) -> Int? {
        if let value = try? decode(Int.self, forKey: key) { return value }
        if let value = try? decode(String.self, forKey: key) { return Int(value) }
        return nil
    }
}
