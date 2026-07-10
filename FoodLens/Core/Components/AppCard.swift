import SwiftUI

struct AppCard<Content: View>: View {
    private let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        content
            .padding(DesignTokens.Spacing.standard)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(DesignTokens.Color.surface)
            .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Radius.card, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: DesignTokens.Radius.card, style: .continuous)
                    .stroke(DesignTokens.Color.border, lineWidth: 1)
            }
    }
}

struct AppCard_Previews: PreviewProvider {
    static var previews: some View {
        AppCard {
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.small) {
                Text("오늘의 식사")
                    .font(.headline)
                Text("기록이 여기에 표시됩니다.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .padding()
        .background(Color(uiColor: .systemGroupedBackground))
    }
}
