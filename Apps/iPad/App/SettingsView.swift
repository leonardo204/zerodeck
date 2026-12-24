import SwiftUI
import ZeroDeckKit

/// 설정(설계서 8절 화면 목록): 자동 잠금, 효과음, 버튼 배치 편집, 테마, 버튼 크기, 연결된 맥, 앱 정보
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
                    Button {
                        state.beginLayoutEditing()
                    } label: {
                        Label("버튼 배치 편집", systemImage: "square.grid.3x3.square")
                    }
                    .disabled(!state.isConnected)
                } header: {
                    Text("버튼 배치")
                } footer: {
                    Text(state.isConnected
                         ? "편집 상태로 들어갑니다. 버튼을 길게 눌러 원하는 칸으로 끌어 놓고, 위쪽 \"완료\"를 누르면 맥에 저장합니다. \"취소\"를 누르면 바꾸기 전으로 되돌립니다."
                         : "맥에 연결된 상태에서만 버튼 배치를 바꿀 수 있습니다.")
                }
                Section {
                    Picker(selection: $state.theme) {
                        ForEach(DeckTheme.allCases) { theme in
                            Label(theme.title, systemImage: theme.symbol).tag(theme)
                        }
                    } label: {
                        Label("테마", systemImage: "paintbrush")
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                } header: {
                    Text("테마")
                } footer: {
                    Text(state.theme.detail ?? "보라, 청록, 남색 테마는 앱 아이콘의 색을 바탕으로 만들었습니다.")
                }
                Section {
                    Picker("버튼 모양", selection: $state.buttonLook) {
                        ForEach(ButtonLook.allCases) { Text($0.title).tag($0) }
                    }
                    Toggle("화면 아래 고정 버튼 표시", isOn: $state.showPinnedBar)
                    PinnedSizePicker(side: $state.pinnedButtonSide)
                        .disabled(!state.showPinnedBar)
                    Toggle("자주 쓰는 순서로 버튼 정렬", isOn: $state.personalize)
                    Picker("맥 상태 크기", selection: $state.statSize) {
                        ForEach(StatSize.allCases) { Text($0.title).tag($0) }
                    }
                    NavigationLink {
                        StatItemsEditor()
                    } label: {
                        LabeledContent("맥 상태 항목", value: "\(state.statEntries.filter(\.on).count)개")
                    }
                } header: {
                    Text("버튼 모양과 고정 버튼")
                } footer: {
                    Text("\"아이콘 가득\"은 앱 아이콘과 기호가 버튼 전체를 채우고 이름을 아래에 작게 표시합니다. \"세련된 기본\"은 차분한 바탕에 색 기호를 올린 모양입니다. \"자주 쓰는 순서로 버튼 정렬\"을 켜면 맥에서 자주 쓰는 앱의 바로가기와 자주 누르는 버튼이 앞에 옵니다. 이용 기록은 맥 안에만 보관하고, 어떤 앱을 얼마나 썼는지만 셉니다(창 제목, 문서, 입력한 글자는 모으지 않습니다). 맥 메뉴 막대의 \"기록 지우기\"로 지울 수 있습니다. 버튼을 길게 누르면 나오는 메뉴에서 \"아래에 고정\"을 누르면 어느 페이지에서든 보이는 고정 버튼이 됩니다(최대 \(DeckConfig.maxPinned)개). \"고정 버튼 크기\"는 버튼 한 개의 최대 크기이며, 버튼이 많으면 화면 폭에 맞춰 줄어듭니다.")
                }
                Section {
                    Picker("재생 정보 표시줄", selection: $state.nowPlayingVisibility) {
                        ForEach(NowPlayingVisibility.allCases) { Text($0.title).tag($0) }
                    }
                } header: {
                    Text("화면 아래 재생 정보")
                } footer: {
                    Text("Music, Spotify에서 재생 중인 곡과 재생 버튼을 보여 주는 표시줄입니다. \"곡 정보가 있을 때만\"은 맥에서 곡을 재생하거나 일시정지해 둔 동안만 보여 줍니다.")
                }
                Section {
                    Toggle("새 맥 알림이 오면 알림 화면 자동으로 열기", isOn: $state.autoShowNotifications)
                } footer: {
                    Text("알림 화면을 닫아 두었어도 맥에 새 알림이 오면 자동으로 엽니다. 끄면 위쪽 종 아이콘에 새 알림 개수만 표시합니다.")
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

/// 고정 버튼 크기: 자동, 작게, 보통, 크게, 아주 크게. Claude Code(MCP)에서 다른 값으로 정했으면 그 값을 함께 표시합니다.
private struct PinnedSizePicker: View {
    @Binding var side: Double?

    /// 선택지 id. 선택지에 없는 값이면 "custom"
    private var selection: Binding<String> {
        Binding {
            IPadSettingsCatalog.pinnedButtonSizes.first { $0.side == side }?.id ?? "custom"
        } set: { id in
            guard let size = IPadSettingsCatalog.pinnedButtonSizes.first(where: { $0.id == id }) else { return }
            side = size.side
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("고정 버튼 크기")
                Spacer()
                Text(IPadSettingsCatalog.pinnedButtonSizeLabel(side))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            Picker("고정 버튼 크기", selection: selection) {
                ForEach(IPadSettingsCatalog.pinnedButtonSizes, id: \.id) { Text($0.title).tag($0.id) }
                if selection.wrappedValue == "custom" {
                    Text("\(Int(side ?? 0))pt").tag("custom")
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
        }
    }
}
