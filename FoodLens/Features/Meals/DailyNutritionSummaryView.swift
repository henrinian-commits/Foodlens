import SwiftUI

struct DailyNutritionSummaryView: View {
    let summary: DailyNutritionSummary

    var body: some View {
        VStack(spacing: DesignTokens.Spacing.standard) {
            energyCard
            nutrientCard
        }
    }

    private var energyCard: some View {
        AppCard {
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.medium) {
                Text("하루 섭취").font(.headline)
                HStack(alignment: .firstTextBaseline, spacing: DesignTokens.Spacing.small) {
                    Text(summary.total.energyKcal, format: .number.precision(.fractionLength(0)))
                        .font(.system(.largeTitle, design: .rounded, weight: .bold))
                        .foregroundStyle(DesignTokens.Color.accent)
                    if let target = summary.target {
                        Text("/ \(target.energyKcal.formatted(.number.precision(.fractionLength(0)))) kcal")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.secondary)
                    } else {
                        Text("kcal")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                }
                balanceMessage
            }
            .accessibilityElement(children: .combine)
        }
    }

    @ViewBuilder
    private var balanceMessage: some View {
        if let excess = summary.excess, excess.energyKcal > 0 {
            Text("오늘 목표보다 약 \(excess.energyKcal.formatted(.number.precision(.fractionLength(0)))) kcal 초과했어요.")
                .font(.subheadline)
                .foregroundStyle(DesignTokens.Color.fat)
        } else if let remaining = summary.remaining {
            Text("오늘 목표 기준 약 \(remaining.energyKcal.formatted(.number.precision(.fractionLength(0)))) kcal가 남아 있어요.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
    }

    private var nutrientCard: some View {
        AppCard {
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.standard) {
                Text("탄수화물 · 단백질 · 지방").font(.headline)
                if let target = summary.target {
                    progress("carbohydrate", "탄수화물", summary.total.carbohydrateGrams, target.carbohydrateGrams, DesignTokens.Color.carbohydrate)
                    progress("protein", "단백질", summary.total.proteinGrams, target.proteinGrams, DesignTokens.Color.protein)
                    progress("fat", "지방", summary.total.fatGrams, target.fatGrams, DesignTokens.Color.fat)
                } else {
                    currentValue("탄수화물", summary.total.carbohydrateGrams, DesignTokens.Color.carbohydrate)
                    currentValue("단백질", summary.total.proteinGrams, DesignTokens.Color.protein)
                    currentValue("지방", summary.total.fatGrams, DesignTokens.Color.fat)
                }
            }
        }
    }

    private func progress(_ id: String, _ name: String, _ current: Double, _ target: Double, _ tint: Color) -> some View {
        NutritionProgressView(
            item: NutrientProgressItem(id: id, name: name, current: current, target: target, unit: "g", tint: tint)
        )
    }

    private func currentValue(_ name: String, _ value: Double, _ tint: Color) -> some View {
        HStack {
            Label(name, systemImage: "circle.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(tint)
            Spacer()
            Text("\(value.formatted(.number.precision(.fractionLength(0...1)))) g")
                .font(.subheadline.monospacedDigit())
        }
        .accessibilityElement(children: .combine)
    }
}

struct DailyNutritionSummaryView_Previews: PreviewProvider {
    static var previews: some View {
        DailyNutritionSummaryView(
            summary: DailyNutritionSummary(
                localDayKey: "gregorian:2026-07-11",
                total: NutritionFacts(energyKcal: 720, carbohydrateGrams: 96, proteinGrams: 35, fatGrams: 21),
                target: NutritionFacts(energyKcal: 2_000, carbohydrateGrams: 250, proteinGrams: 110, fatGrams: 62),
                mealCount: 2
            )
        )
        .padding()
    }
}
