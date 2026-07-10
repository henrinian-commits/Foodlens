import SwiftUI

struct SettingsView: View {
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: DesignTokens.Spacing.standard) {
                    AppCard {
                        VStack(alignment: .leading, spacing: DesignTokens.Spacing.medium) {
                            Label("개인 테스트 준비", systemImage: "checkmark.shield.fill")
                                .font(.headline)
                                .foregroundStyle(DesignTokens.Color.accent)
                            Text("현재 버전은 로컬 UI 기반만 포함합니다. 사진 분석과 데이터 저장은 아직 연결되지 않았습니다.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }

                    AppCard {
                        LabeledContent("지원 버전", value: "iOS 17 이상")
                            .font(.subheadline)
                        Divider()
                        LabeledContent("작업명", value: "FoodLens")
                            .font(.subheadline)
                    }
                }
                .padding(DesignTokens.Spacing.standard)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("설정")
        }
    }
}

struct SettingsView_Previews: PreviewProvider {
    static var previews: some View {
        SettingsView()
            .modelContainer(PreviewData.container)
            .dynamicTypeSize(.accessibility3)
    }
}
