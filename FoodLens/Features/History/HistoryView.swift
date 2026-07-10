import SwiftUI

struct HistoryView: View {
    var body: some View {
        NavigationStack {
            ScrollView {
                AppCard {
                    StatusView(
                        content: StatusContent(
                            symbol: "calendar.badge.clock",
                            title: "식사 기록이 없어요",
                            message: "날짜별 식사와 영양 합계가 이곳에 표시됩니다."
                        )
                    )
                }
                .padding(DesignTokens.Spacing.standard)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("기록")
        }
    }
}

struct HistoryView_Previews: PreviewProvider {
    static var previews: some View {
        HistoryView()
            .modelContainer(PreviewData.container)
    }
}
