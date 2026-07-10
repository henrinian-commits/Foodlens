import SwiftUI
import SwiftData

@main
@MainActor
struct FoodLensApp: App {
    private let modelContainer: ModelContainer
    private let appContainer: AppContainer

    init() {
        do {
            let modelContainer = try ModelContainerFactory.makePersistent()
            self.modelContainer = modelContainer
            self.appContainer = .live(modelContainer: modelContainer)
        } catch {
            fatalError("FoodLens persistent store creation failed: \(error)")
        }
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(\.appContainer, appContainer)
                .modelContainer(modelContainer)
        }
    }
}
