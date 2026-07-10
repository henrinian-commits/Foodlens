import Foundation
import SwiftData

enum ModelContainerFactory {
    static let schema = Schema(versionedSchema: SchemaV1.self)

    static func makePersistent() throws -> ModelContainer {
        let storeDirectory = try persistentStoreDirectory()
        return try makePersistent(at: storeDirectory.appendingPathComponent("FoodLens.store"))
    }

    static func makeInMemory() throws -> ModelContainer {
        let configuration = ModelConfiguration(
            "FoodLensPreview",
            schema: schema,
            isStoredInMemoryOnly: true,
            allowsSave: true,
            groupContainer: .none,
            cloudKitDatabase: .none
        )
        return try makeContainer(configuration: configuration)
    }

    static func makePersistent(at storeURL: URL) throws -> ModelContainer {
        let configuration = ModelConfiguration(
            "FoodLensTest",
            schema: schema,
            url: storeURL,
            allowsSave: true,
            cloudKitDatabase: .none
        )
        return try makeContainer(configuration: configuration)
    }

    private static func makeContainer(configuration: ModelConfiguration) throws -> ModelContainer {
        try ModelContainer(
            for: schema,
            migrationPlan: FoodLensMigrationPlan.self,
            configurations: [configuration]
        )
    }

    private static func persistentStoreDirectory() throws -> URL {
        let applicationSupport = try FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        var directory = applicationSupport.appendingPathComponent("FoodLens", isDirectory: true)
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )

        var resourceValues = URLResourceValues()
        resourceValues.isExcludedFromBackup = true
        try directory.setResourceValues(resourceValues)
        return directory
    }
}
