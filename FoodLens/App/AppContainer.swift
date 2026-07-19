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
    let nutritionPipeline: NutritionPipelineV2

    @MainActor
    static func live(modelContainer: ModelContainer) -> AppContainer {
        AppContainer(runtime: .live,
            repository: SwiftDataRepository(modelContext: modelContainer.mainContext),
            foodImageAnalyzers: makeLiveAnalyzers(),
            nutritionPipeline: makeNutritionPipeline())
    }

    static let preview = AppContainer(
        runtime: .preview,
        repository: nil,
        foodImageAnalyzers: .mock,
        nutritionPipeline: makePreviewNutritionPipeline()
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

    private static func makeNutritionPipeline() -> NutritionPipelineV2 {
        let tracker = NutritionOrphanTaskTracker(maximumTasks: 4)
        let registry = NutritionInFlightRegistry(
            maximumProviderConcurrency: 2,
            orphanTracker: tracker
        )
#if DEBUG
        let remote = try? MFDSNutritionRepository(configuration: MFDSConfiguration.debug())
        let provider = remote.map { MFDSRemoteNutritionProviderV2(repository: $0) }
#else
        let provider: MFDSRemoteNutritionProviderV2? = nil
#endif
        return .production(
            remoteProvider: provider,
            clock: ContinuousNutritionPipelineClock(),
            inFlightRegistry: registry
        )
    }

    private static func makePreviewNutritionPipeline() -> NutritionPipelineV2 {
        guard let catalog = try? LocalNutritionCatalog.bundled() else {
            return .production(
                remoteProvider: StubNutritionProvider(),
                clock: StubNutritionPipelineClock()
            )
        }
        return NutritionPipelineV2(
            catalog: catalog,
            remoteProvider: StubNutritionProvider(),
            clock: StubNutritionPipelineClock()
        )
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
