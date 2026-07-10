import SwiftUI

struct StatisticsView: View {
    var body: some View {
        NavigationStack {
            ScrollView {
                AppCard {
                    StatusView(
                        content: StatusContent(
                            symbol: "chart.bar.xaxis",
                            title: "아직 통계를 만들 수 없어요",
                            message: "식사를 기록하면 7일 평균과 기록 빈도를 확인할 수 있어요."
                        )
                    )
                }
                .padding(DesignTokens.Spacing.standard)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("통계")
        }
    }
}

struct StatisticsView_Previews: PreviewProvider {
    static var previews: some View {
        StatisticsView()
            .modelContainer(PreviewData.container)
            .preferredColorScheme(.dark)
    }
}
