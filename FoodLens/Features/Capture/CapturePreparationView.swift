import SwiftUI

struct CapturePreparationProgressView: View {
    let isPreparing: Bool
    let onCancel: () -> Void

    var body: some View {
        NavigationStack {
            VStack(spacing: DesignTokens.Spacing.large) {
                ProgressView()
                    .controlSize(.large)
                    .accessibilityLabel(isPreparing ? "준비 중" : "이미지 처리 중")

                VStack(spacing: DesignTokens.Spacing.small) {
                    Text(isPreparing ? "준비 중" : "이미지 처리 중")
                        .font(.headline)
                    Text("이미지를 준비하고 있어요")
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .navigationTitle("사진 확인")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("취소", action: onCancel)
                }
            }
            .accessibilityIdentifier("capture.preparation.processing")
        }
    }
}

struct CapturePreparationCompleteView: View {
    let image: PreparedImage
    let onAnalyze: () -> Void
    let onReselect: () -> Void
    let onCancel: () -> Void

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if let preview = UIImage(data: image.jpegData) {
                    Image(uiImage: preview)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Color.black)
                        .accessibilityLabel("전처리된 음식 사진")
                }

                VStack(spacing: DesignTokens.Spacing.medium) {
                    Label("처리 완료", systemImage: "checkmark.circle.fill")
                        .font(.headline)
                        .foregroundStyle(DesignTokens.Color.accent)

                    Text("\(image.pixelWidth)×\(image.pixelHeight) · \(image.byteCount.formatted(.byteCount(style: .file)))")
                        .font(.footnote)
                        .foregroundStyle(.secondary)

                    Button("음식 분석", action: onAnalyze).buttonStyle(.borderedProminent).controlSize(.large)
                    Button("사진 다시 선택", action: onReselect).buttonStyle(.bordered).controlSize(.large)
                }
                .padding(DesignTokens.Spacing.standard)
                .frame(maxWidth: .infinity)
                .background(.bar)
            }
            .navigationTitle("사진 준비 완료")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("취소", action: onCancel)
                }
            }
            .accessibilityIdentifier("capture.preparation.complete")
        }
    }
}

struct CapturePreparationFailureView: View {
    let message: String
    let onRetry: () -> Void
    let onReselect: () -> Void
    let onCancel: () -> Void

    var body: some View {
        NavigationStack {
            VStack(spacing: DesignTokens.Spacing.large) {
                StatusView(
                    content: StatusContent(
                        symbol: "exclamationmark.triangle.fill",
                        title: "처리 실패",
                        message: message
                    )
                )

                VStack(spacing: DesignTokens.Spacing.medium) {
                    Button("다시 시도", action: onRetry)
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                    Button("사진 다시 선택", action: onReselect)
                        .buttonStyle(.bordered)
                        .controlSize(.large)
                }
            }
            .padding(DesignTokens.Spacing.large)
            .navigationTitle("사진 확인")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("취소", action: onCancel)
                }
            }
            .accessibilityIdentifier("capture.preparation.failed")
        }
    }
}

#Preview("Processing") {
    CapturePreparationProgressView(isPreparing: false, onCancel: {})
}
