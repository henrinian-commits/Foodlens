import SwiftUI

struct StatusContent {
    let symbol: String
    let title: String
    let message: String
    var tint: Color = DesignTokens.Color.accent
}

struct StatusView: View {
    let content: StatusContent

    var body: some View {
        VStack(spacing: DesignTokens.Spacing.medium) {
            Image(systemName: content.symbol)
                .font(.system(.largeTitle, design: .rounded, weight: .semibold))
                .foregroundStyle(content.tint)
                .accessibilityHidden(true)

            VStack(spacing: DesignTokens.Spacing.xSmall) {
                Text(content.title)
                    .font(.headline)
                    .multilineTextAlignment(.center)
                Text(content.message)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(DesignTokens.Spacing.large)
        .accessibilityElement(children: .combine)
    }
}

struct StatusView_Previews: PreviewProvider {
    static var previews: some View {
        StatusView(
            content: StatusContent(
                symbol: "fork.knife",
                title: "아직 기록이 없어요",
                message: "저장한 식사가 이곳에 표시됩니다."
            )
        )
        .padding()
    }
}
