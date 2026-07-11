import SwiftUI

struct MealCardPresentation {
    struct FoodRow: Equatable {
        let id: UUID
        let name: String
        let amountText: String
        let energyKcal: Double
    }

    let mealType: MealType
    let eatenAt: Date
    let totalEnergyKcal: Double
    let foods: [FoodRow]

    init(meal: MealEntry) {
        mealType = meal.mealType
        eatenAt = meal.eatenAt
        totalEnergyKcal = meal.nutritionTotal.energyKcal
        foods = meal.foods.sorted { $0.createdAt < $1.createdAt }.map {
            FoodRow(
                id: $0.id,
                name: $0.name,
                amountText: "\($0.portion.estimatedAmount.formatted(.number.precision(.fractionLength(0...1)))) \($0.portion.unit.symbol)",
                energyKcal: $0.nutritionSnapshot.energyKcal
            )
        }
    }
}

struct MealCardView: View {
    let meal: MealEntry
    let onEditMeal: () -> Void
    let onAddFood: () -> Void
    let onDeleteMeal: () -> Void
    let onEditFood: (FoodEntry) -> Void
    let onDeleteFood: (FoodEntry) -> Void

    private var presentation: MealCardPresentation { MealCardPresentation(meal: meal) }

    var body: some View {
        AppCard {
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.medium) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: DesignTokens.Spacing.xSmall) {
                        Text("\(presentation.mealType.displayName) · \(presentation.eatenAt.formatted(date: .omitted, time: .shortened))")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Text("총 \(presentation.totalEnergyKcal.formatted(.number.precision(.fractionLength(0)))) kcal")
                            .font(.title3.bold())
                    }
                    Spacer()
                    Menu {
                        Button("식사 편집", systemImage: "pencil", action: onEditMeal)
                        Button("이 식사에 음식 추가", systemImage: "plus", action: onAddFood)
                        Button("식사 전체 삭제", systemImage: "trash", role: .destructive, action: onDeleteMeal)
                    } label: {
                        Image(systemName: "ellipsis.circle").font(.title3).frame(width: 44, height: 44)
                    }
                    .accessibilityLabel("식사 메뉴")
                }

                Divider()
                ForEach(meal.foods.sorted { $0.createdAt < $1.createdAt }) { food in
                    HStack(spacing: DesignTokens.Spacing.small) {
                        Button { onEditFood(food) } label: {
                            HStack(alignment: .firstTextBaseline) {
                                VStack(alignment: .leading, spacing: DesignTokens.Spacing.xSmall) {
                                    Text(food.name).font(.body.weight(.semibold)).foregroundStyle(.primary)
                                    Text("\(food.portion.estimatedAmount.formatted(.number.precision(.fractionLength(0...1)))) \(food.portion.unit.symbol) · \(food.portion.count.formatted(.number.precision(.fractionLength(0...1))))회")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text("\(food.nutritionSnapshot.energyKcal.formatted(.number.precision(.fractionLength(0)))) kcal")
                                    .font(.subheadline.monospacedDigit()).foregroundStyle(.primary)
                            }
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(food.name), \(food.nutritionSnapshot.energyKcal.formatted(.number.precision(.fractionLength(0)))) kcal")
                        .accessibilityHint("음식 편집")
                        Button { onEditFood(food) } label: {
                            Image(systemName: "pencil").frame(width: 44, height: 44)
                        }
                        .accessibilityLabel("\(food.name) 편집")
                        Button(role: .destructive) { onDeleteFood(food) } label: {
                            Image(systemName: "trash").frame(width: 44, height: 44)
                        }
                        .accessibilityLabel("\(food.name) 삭제")
                    }
                }
            }
        }
    }
}

struct MealCardView_Previews: PreviewProvider {
    static var previews: some View {
        MealCardView(
            meal: PreviewData.sampleMeal,
            onEditMeal: {},
            onAddFood: {},
            onDeleteMeal: {},
            onEditFood: { _ in },
            onDeleteFood: { _ in }
        )
        .padding()
        .modelContainer(PreviewData.container)
    }
}
