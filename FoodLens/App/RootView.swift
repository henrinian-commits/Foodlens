import SwiftUI
import SwiftData

enum AppLaunchDestination: Equatable {
    case onboarding
    case mainTabs

    static func resolve(settings: AppSettings?) -> AppLaunchDestination {
        settings?.isOnboardingComplete == true ? .mainTabs : .onboarding
    }
}

struct RootView: View {
    @Environment(\.appContainer) private var appContainer
    @Query(sort: \AppSettings.updatedAt, order: .reverse) private var settings: [AppSettings]

    var body: some View {
        switch AppLaunchDestination.resolve(settings: settings.first) {
        case .onboarding:
            OnboardingView(repository: appContainer.repository)
        case .mainTabs:
            MainTabView()
        }
    }
}

private struct MainTabView: View {
    private enum Tab: Hashable {
        case today
        case history
        case statistics
        case settings
    }

    @State private var selection: Tab = .today

    var body: some View {
        TabView(selection: $selection) {
            TodayView {
                selection = .settings
            }
                .tabItem { Label("오늘", systemImage: "sun.max.fill") }
                .tag(Tab.today)

            HistoryView()
                .tabItem { Label("기록", systemImage: "calendar") }
                .tag(Tab.history)

            StatisticsView()
                .tabItem { Label("통계", systemImage: "chart.bar.xaxis") }
                .tag(Tab.statistics)

            SettingsView()
                .tabItem { Label("설정", systemImage: "gearshape.fill") }
                .tag(Tab.settings)
        }
        .tint(DesignTokens.Color.accent)
    }
}

struct RootView_Previews: PreviewProvider {
    static var previews: some View {
        Group {
            RootView()
                .environment(\.appContainer, .preview)
                .modelContainer(PreviewData.container)
                .preferredColorScheme(.light)
                .previewDisplayName("Light")

            RootView()
                .environment(\.appContainer, .preview)
                .modelContainer(PreviewData.container)
                .preferredColorScheme(.dark)
                .previewDisplayName("Dark")

            RootView()
                .environment(\.appContainer, .preview)
                .modelContainer(PreviewData.emptyContainer)
                .previewDisplayName("First Launch")
        }
    }
}
