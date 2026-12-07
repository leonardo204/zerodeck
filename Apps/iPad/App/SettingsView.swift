import SwiftUI
import ZeroDeckKit

/// 설정(설계서 8절 화면 목록): 자동 잠금, 버튼 크기, 효과음, 연결된 맥, 앱 정보
struct SettingsView: View {
    @Environment(AppState.self) private var state
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        @Bindable var state = state
        NavigationStack {
            Form {
                Section {
                    Toggle("앱을 켜 두는 동안 자동 잠금 끄기", isOn: $state.keepAwake)
                    Toggle("버튼 누를 때 효과음", isOn: $state.tapSound)
                } footer: {
                    Text("책상 옆에 세워 두고 쓸 때는 자동 잠금을 끄고 화면 밝기를 조금 낮추는 것을 권장합니다.")
                }
                Section {
                    VStack(alignment: .leading) {
                        Text("버튼 크기 \(Int(state.preferredButtonSide))pt")
                        Slider(value: $state.preferredButtonSide, in: 90...160, step: 5)
                    }
                } header: {
                    Text("버튼 크기")
                } footer: {
                    Text("화면 크기에 맞춤 배치에서 목표로 하는 버튼 크기입니다. 작게 하면 한 화면에 버튼이 더 많이 들어갑니다.")
                }
                Section("연결된 맥") {
                    LabeledContent("상태", value: state.connection.statusLabel)
                    if let creds = state.connection.credentials {
                        LabeledContent("맥 이름", value: creds.agentName)
                        LabeledContent("인증서 확인 값", value: Pairing.shortFingerprint(creds.fingerprint))
                    }
                    Button("맥 연결 설정") {
                        dismiss()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { state.connection.showSetup = true }
                    }
                }
                Section("앱 정보") {
                    LabeledContent("버전", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "-")
                    LabeledContent("설정 버전", value: "\(state.config.version)")
                    Link("사용 설명서(GitHub)", destination: URL(string: "https://github.com/leonardo204/zerodeck#readme")!)
                }
            }
            .navigationTitle("설정")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("닫기") { dismiss() } }
            }
        }
        .tint(.deckLit)
    }
}
