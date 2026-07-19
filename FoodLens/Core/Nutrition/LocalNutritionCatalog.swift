import Foundation

struct LocalNutritionCatalog: Sendable {
    struct Document: Codable, Equatable, Sendable {
        let schemaVersion: Int
        let dataVersion: String
        let records: [Record]
    }

    struct Record: Codable, Equatable, Sendable {
        let canonicalID: String
        let canonicalName: String
        let aliases: [String]
        let cookingMethod: String
        let category: String
        let basisAmount: Double
        let basisUnit: PortionUnit
        let kcal: Double
        let carbohydrate: Double
        let protein: Double
        let fat: Double
        let sourceName: String
        let sourceID: String
        let dataVersion: String

        var nutrition: NutritionFacts {
            NutritionFacts(
                energyKcal: kcal,
                carbohydrateGrams: carbohydrate,
                proteinGrams: protein,
                fatGrams: fat
            )
        }
    }

    enum LoadError: Error, Equatable, Sendable {
        case missingResource
        case malformedJSON
        case unsupportedSchema
        case invalidRecord(String)
        case duplicateCanonicalID(String)

        var logCode: String {
            switch self {
            case .missingResource: "missing_resource"
            case .malformedJSON: "malformed_json"
            case .unsupportedSchema: "unsupported_schema"
            case .invalidRecord: "invalid_record"
            case .duplicateCanonicalID: "duplicate_canonical_id"
            }
        }
    }

    enum Lookup: Equatable, Sendable {
        case resolved(Record)
        case unitMismatch
        case miss
    }

    let dataVersion: String
    let records: [Record]
    private let recordsByName: [String: [Record]]

    init(data: Data) throws {
        let document: Document
        do {
            document = try JSONDecoder().decode(Document.self, from: data)
        } catch {
            throw LoadError.malformedJSON
        }
        guard document.schemaVersion == 1 else { throw LoadError.unsupportedSchema }
        var canonicalIDs = Set<String>()
        for record in document.records {
            guard !record.canonicalID.isEmpty,
                  !record.canonicalName.isEmpty,
                  record.basisAmount.isFinite,
                  record.basisAmount > 0,
                  record.kcal.isFinite,
                  record.kcal > 0,
                  [record.carbohydrate, record.protein, record.fat].allSatisfy({ $0.isFinite && $0 >= 0 }),
                  !record.sourceName.isEmpty,
                  !record.sourceID.isEmpty,
                  record.dataVersion == document.dataVersion else {
                throw LoadError.invalidRecord(record.canonicalID)
            }
            guard canonicalIDs.insert(record.canonicalID).inserted else {
                throw LoadError.duplicateCanonicalID(record.canonicalID)
            }
        }
        dataVersion = document.dataVersion
        records = document.records
        var index: [String: [Record]] = [:]
        for record in records {
            for name in [record.canonicalName] + record.aliases {
                index[Self.normalizedKey(name), default: []].append(record)
            }
        }
        recordsByName = index
    }

    static func bundled(bundle: Bundle? = nil) throws -> Self {
        let resolvedBundle = bundle ?? Bundle(for: LocalNutritionCatalogBundleToken.self)
        guard let url = resolvedBundle.url(forResource: "LocalNutritionCatalog.v1", withExtension: "json") else {
            throw LoadError.missingResource
        }
        return try Self(data: Data(contentsOf: url))
    }

    func lookup(_ request: NutritionResolutionRequest) -> Lookup {
        let key = Self.normalizedKey(request.name)
        guard let named = recordsByName[key], !named.isEmpty else { return .miss }
        guard !isProduct(request), !isBroad(request.name) else { return .miss }
        let cookingCompatible = named.filter { cookingMatches(record: $0, request: request) }
        guard !cookingCompatible.isEmpty else { return .miss }
        guard let matched = cookingCompatible.first(where: { $0.basisUnit == request.portion.unit }) else {
            return .unitMismatch
        }
        return .resolved(matched)
    }

    static func normalizedKey(_ value: String) -> String {
        value.precomposedStringWithCanonicalMapping.lowercased().unicodeScalars
            .filter { CharacterSet.alphanumerics.contains($0) }
            .map(String.init)
            .joined()
    }

    private func cookingMatches(record: Record, request: NutritionResolutionRequest) -> Bool {
        let explicit = Self.normalizedKey(request.name + request.preparation)
        let method = record.cookingMethod
        let conflicts: [String: [String]] = [
            "raw": ["삶", "튀김", "후라이", "프라이", "구운", "찐"],
            "boiled": ["생", "튀김", "후라이", "프라이", "구운"],
            "pan_fried": ["생", "삶", "찐"],
            "deep_fried": ["생", "삶", "찐"],
            "cooked": ["생"]
        ]
        return !(conflicts[method] ?? []).contains { explicit.contains(Self.normalizedKey($0)) }
    }

    private func isProduct(_ request: NutritionResolutionRequest) -> Bool {
        let key = Self.normalizedKey(request.category + request.name)
        return ["제품", "브랜드", "상용", "가공", "processed", "product"].contains { key.contains($0) }
    }

    private func isBroad(_ name: String) -> Bool {
        ["피자", "빵", "샐러드", "음료", "국", "찌개"].contains(Self.normalizedKey(name))
    }
}

private final class LocalNutritionCatalogBundleToken {}

enum LocalNutritionCatalogAvailability: Sendable {
    case available(LocalNutritionCatalog)
    case unavailable(LocalNutritionCatalog.LoadError)
}

enum LocalNutritionCatalogLoader {
    static func load(data: Data?) -> LocalNutritionCatalogAvailability {
        guard let data else { return .unavailable(.missingResource) }
        do {
            return .available(try LocalNutritionCatalog(data: data))
        } catch let error as LocalNutritionCatalog.LoadError {
            return .unavailable(error)
        } catch {
            return .unavailable(.malformedJSON)
        }
    }

    static func bundled(bundle: Bundle? = nil) -> LocalNutritionCatalogAvailability {
        let resolvedBundle = bundle ?? Bundle(for: LocalNutritionCatalogBundleToken.self)
        guard let url = resolvedBundle.url(
            forResource: "LocalNutritionCatalog.v1",
            withExtension: "json"
        ), let data = try? Data(contentsOf: url) else {
            return .unavailable(.missingResource)
        }
        return load(data: data)
    }
}
