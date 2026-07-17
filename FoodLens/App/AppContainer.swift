import SwiftUI
import SwiftData

struct AppContainer {
    enum Runtime {
        case live
        case preview
    }

    let runtime: Runtime
    let repository: SwiftDataRepository?
    let foodImageAnalyzers: FoodImageAnalyzerSet
    let nutritionRepository: any NutritionRepository

    @MainActor
    static func live(modelContainer: ModelContainer) -> AppContainer {
        AppContainer(runtime: .live,
            repository: SwiftDataRepository(modelContext: modelContainer.mainContext),
            foodImageAnalyzers: makeLiveAnalyzers(),
            nutritionRepository: makeNutritionRepository())
    }

    static let preview = AppContainer(
        runtime: .preview,
        repository: nil,
        foodImageAnalyzers: .mock,
        nutritionRepository: CompositeNutritionRepository(remote: nil)
    )

    private static func makeLiveAnalyzers() -> FoodImageAnalyzerSet {
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil {
            return .mock
        }
#if DEBUG
        do {
            let fastConfiguration = try GeminiConfiguration.debug(profile: .fast)
            let accurateConfiguration = try GeminiConfiguration.debug(profile: .accurate)
            return FoodImageAnalyzerSet(
                fast: GeminiFoodImageAnalyzer(client: GeminiAPIClient(configuration: fastConfiguration)),
                accurate: GeminiFoodImageAnalyzer(client: GeminiAPIClient(configuration: accurateConfiguration))
            )
        } catch let error as GeminiAnalysisError {
            let analyzer = UnavailableFoodImageAnalyzer(error: error)
            return FoodImageAnalyzerSet(fast: analyzer, accurate: analyzer)
        } catch {
            let analyzer = UnavailableFoodImageAnalyzer(error: .invalidConfiguration)
            return FoodImageAnalyzerSet(fast: analyzer, accurate: analyzer)
        }
#else
        let analyzer = UnavailableFoodImageAnalyzer(error: .directAPIForbidden)
        return FoodImageAnalyzerSet(fast: analyzer, accurate: analyzer)
#endif
    }

    private static func makeNutritionRepository() -> any NutritionRepository {
#if DEBUG
        let remote = try? MFDSNutritionRepository(configuration: MFDSConfiguration.debug())
        return CompositeNutritionRepository(remote: remote)
#else
        return CompositeNutritionRepository(remote: nil)
#endif
    }
}

private struct AppContainerKey: EnvironmentKey {
    static let defaultValue = AppContainer.preview
}

extension EnvironmentValues {
    var appContainer: AppContainer {
        get { self[AppContainerKey.self] }
        set { self[AppContainerKey.self] = newValue }
    }
}
