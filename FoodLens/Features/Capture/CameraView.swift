import SwiftUI

struct CameraView: View {
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @ObservedObject var controller: CameraSessionController
    let onCancel: () -> Void

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            content
        }
        .preferredColorScheme(.dark)
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active: controller.startIfAuthorized()
            case .inactive, .background: controller.stopSession()
            @unknown default: controller.stopSession()
            }
        }
        .onDisappear { controller.shutdown() }
        .alert("카메라를 시작하지 못했어요", isPresented: errorAlert) {
            Button("확인", role: .cancel) { controller.clearError() }
        } message: {
            Text(controller.errorMessage ?? "다시 시도해 주세요.")
        }
    }

    @ViewBuilder
    private var content: some View {
        switch controller.accessPresentation {
        case .ready:
            cameraContent
        case .requesting:
            ProgressView("카메라 권한 확인 중")
                .tint(.white)
                .foregroundStyle(.white)
        case .denied:
            permissionMessage(
                title: "카메라 접근이 꺼져 있어요",
                message: "설정에서 FoodLens의 카메라 접근을 허용해 주세요.",
                showsSettings: true
            )
        case .restricted:
            permissionMessage(
                title: "카메라 사용이 제한되어 있어요",
                message: "기기의 콘텐츠 및 개인정보 보호 설정을 확인해 주세요.",
                showsSettings: false
            )
        case .unavailable:
            permissionMessage(
                title: "카메라를 사용할 수 없어요",
                message: "시뮬레이터에서는 사진 보관함을 사용해 주세요.",
                showsSettings: false
            )
        }
    }

    private var cameraContent: some View {
        ZStack {
            CameraPreview(session: controller.session)
                .ignoresSafeArea()

            VStack {
                HStack {
                    Button("취소", action: onCancel)
                        .font(.headline)
                        .foregroundStyle(.white)
                        .frame(minWidth: 44, minHeight: 44)
                    Spacer()
                }
                .padding(.horizontal, DesignTokens.Spacing.standard)
                .padding(.top, DesignTokens.Spacing.small)

                Spacer()

                Button(action: controller.capturePhoto) {
                    ZStack {
                        Circle().fill(.white).frame(width: 72, height: 72)
                        Circle().stroke(.black.opacity(0.45), lineWidth: 2).frame(width: 62, height: 62)
                        if controller.isCapturing {
                            ProgressView().tint(.black)
                        }
                    }
                    .frame(width: 88, height: 88)
                }
                .disabled(!controller.isRunning || controller.isCapturing)
                .accessibilityLabel("사진 촬영")
                .accessibilityHint("후면 카메라로 음식 사진을 촬영합니다")
                .padding(.bottom, DesignTokens.Spacing.large)
            }
        }
    }

    private func permissionMessage(title: String, message: String, showsSettings: Bool) -> some View {
        VStack(spacing: DesignTokens.Spacing.large) {
            StatusView(
                content: StatusContent(
                    symbol: "camera.fill",
                    title: title,
                    message: message,
                    tint: .white
                )
            )
            .foregroundStyle(.white)

            if showsSettings {
                Button("설정 열기") {
                    guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
                    openURL(url)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            }

            Button("취소", action: onCancel)
                .buttonStyle(.bordered)
                .controlSize(.large)
                .tint(.white)
        }
        .padding(DesignTokens.Spacing.large)
    }

    private var errorAlert: Binding<Bool> {
        Binding(
            get: { controller.errorMessage != nil },
            set: { if !$0 { controller.clearError() } }
        )
    }
}
