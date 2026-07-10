import SwiftUI
import SwiftData

struct AppContainer {
    enum Runtime {
        case live
        case preview
    }

    let runtime: Runtime
    let repository: SwiftDataRepository?

    @MainActor
    static func live(modelContainer: ModelContainer) -> AppContainer {
        AppContainer(
            runtime: .live,
            repository: SwiftDataRepository(modelContext: modelContainer.mainContext)
        )
    }

    static let preview = AppContainer(runtime: .preview, repository: nil)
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
