import SwiftUI

struct TodayView: View {
    private let nutrients = [
        NutrientProgressItem(id: "carbohydrate", name: "탄수화물", current: 0, target: 250, unit: "g", tint: DesignTokens.Color.carbohydrate),
        NutrientProgressItem(id: "protein", name: "단백질", current: 0, target: 110, unit: "g", tint: DesignTokens.Color.protein),
        NutrientProgressItem(id: "fat", name: "지방", current: 0, target: 60, unit: "g", tint: DesignTokens.Color.fat)
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: DesignTokens.Spacing.standard) {
                    calorieCard
                    nutritionCard
                    mealCard
                }
                .padding(.horizontal, DesignTokens.Spacing.standard)
                .padding(.bottom, DesignTokens.Spacing.large)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("오늘")
        }
    }

    private var calorieCard: some View {
        AppCard {
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.medium) {
                Text("오늘의 에너지")
                    .font(.headline)
                HStack(alignment: .firstTextBaseline, spacing: DesignTokens.Spacing.small) {
                    Text("0")
                        .font(.system(.largeTitle, design: .rounded, weight: .bold))
                        .foregroundStyle(DesignTokens.Color.accent)
                    Text("kcal")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                Text("프로필을 설정하면 개인 목표와 남은 섭취량을 볼 수 있어요.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
        }
    }

    private var nutritionCard: some View {
        AppCard {
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.standard) {
                Text("탄수화물 · 단백질 · 지방")
                    .font(.headline)
                ForEach(nutrients) { item in
                    NutritionProgressView(item: item)
                }
            }
        }
    }

    private var mealCard: some View {
        AppCard {
            StatusView(
                content: StatusContent(
                    symbol: "fork.knife",
                    title: "오늘 기록한 식사가 없어요",
                    message: "음식 기록 기능은 다음 구현 단계에서 연결됩니다."
                )
            )
        }
    }
}

struct TodayView_Previews: PreviewProvider {
    static var previews: some View {
        Group {
            TodayView()
                .modelContainer(PreviewData.container)
                .preferredColorScheme(.light)
                .previewDisplayName("Light")

            TodayView()
                .modelContainer(PreviewData.container)
                .preferredColorScheme(.dark)
                .dynamicTypeSize(.accessibility2)
                .previewDisplayName("Dark, Large Text")
        }
    }
}
