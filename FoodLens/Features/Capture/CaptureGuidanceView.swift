import SwiftUI

struct CaptureGuidanceView: View {
    let onContinue: (_ hideForFuture: Bool) -> Void
    let onCancel: () -> Void

    var body: some View {
        NavigationStack {
            List {
                guidanceRow("viewfinder", "접시 전체가 보이도록 촬영")
                guidanceRow("square.3.layers.3d", "음식이 서로 지나치게 가려지지 않게 촬영")
                guidanceRow("hand.raised.fill", "가능한 한 흔들리지 않게 촬영")
                guidanceRow("arrow.down.to.line", "위쪽 각도가 양 추정에 유리함")
                guidanceRow("circle.dashed", "접시 크기나 기준 물체는 선택 사항")
            }
            .navigationTitle("촬영 도움말")
            .navigationBarTitleDisplayMode(.inline)
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: DesignTokens.Spacing.small) {
                    Button("촬영 시작") { onContinue(false) }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .frame(maxWidth: .infinity)
                    Button("다시 보지 않기") { onContinue(true) }
                        .buttonStyle(.bordered)
                        .controlSize(.large)
                        .frame(maxWidth: .infinity)
                }
                .padding(DesignTokens.Spacing.standard)
                .background(.bar)
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("취소", action: onCancel)
                }
            }
        }
    }

    private func guidanceRow(_ symbol: String, _ text: String) -> some View {
        Label(text, systemImage: symbol)
            .font(.body)
            .padding(.vertical, DesignTokens.Spacing.small)
            .accessibilityElement(children: .combine)
    }
}

struct CaptureGuidanceView_Previews: PreviewProvider {
    static var previews: some View {
        CaptureGuidanceView(onContinue: { _ in }, onCancel: {})
    }
}
