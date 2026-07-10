import SwiftUI

struct NutrientProgressItem: Identifiable {
    let id: String
    let name: String
    let current: Double
    let target: Double
    let unit: String
    let tint: Color
}

struct NutritionProgressView: View {
    let item: NutrientProgressItem

    private var safeTarget: Double {
        max(item.target, 1)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.small) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline) {
                    label
                    Spacer(minLength: DesignTokens.Spacing.small)
                    value
                }
                VStack(alignment: .leading, spacing: DesignTokens.Spacing.xSmall) {
                    label
                    value
                }
            }

            ProgressView(value: min(max(item.current, 0), safeTarget), total: safeTarget)
                .tint(item.tint)
                .accessibilityLabel(item.name)
                .accessibilityValue("\(item.current.formatted(.number.precision(.fractionLength(0)))) / \(item.target.formatted(.number.precision(.fractionLength(0)))) \(item.unit)")
        }
    }

    private var label: some View {
        Label(item.name, systemImage: "circle.fill")
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(item.tint)
            .labelStyle(NutrientLabelStyle())
    }

    private var value: some View {
        Text("\(item.current.formatted(.number.precision(.fractionLength(0)))) / \(item.target.formatted(.number.precision(.fractionLength(0)))) \(item.unit)")
            .font(.subheadline.monospacedDigit())
            .foregroundStyle(.secondary)
    }
}

private struct NutrientLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: DesignTokens.Spacing.small) {
            configuration.icon
                .font(.caption2)
            configuration.title
        }
    }
}

struct NutritionProgressView_Previews: PreviewProvider {
    static var previews: some View {
        AppCard {
            VStack(spacing: DesignTokens.Spacing.standard) {
                NutritionProgressView(
                    item: NutrientProgressItem(
                        id: "carbohydrate",
                        name: "탄수화물",
                        current: 126,
                        target: 250,
                        unit: "g",
                        tint: DesignTokens.Color.carbohydrate
                    )
                )
                NutritionProgressView(
                    item: NutrientProgressItem(
                        id: "protein",
                        name: "단백질",
                        current: 62,
                        target: 110,
                        unit: "g",
                        tint: DesignTokens.Color.protein
                    )
                )
            }
        }
        .padding()
        .dynamicTypeSize(.accessibility3)
    }
}
