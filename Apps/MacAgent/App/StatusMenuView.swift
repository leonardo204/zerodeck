import SwiftUI
import ZeroDeckKit

struct StatusMenuView: View {
    @Environment(AgentModel.self) private var model
    @Environment(UpdateChecker.self) private var updater

    var body: some View {
        @Bindable var model = model
        @Bindable var updater = updater
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable().frame(width: 32, height: 32)
                VStack(alignment: .leading, spacing: 2) {
                    Text("zerodeck Agent").font(.headline)
                    Text(model.connectedCount > 0 ? "아이패드 \(model.connectedCount)대 연결됨" : "아이패드 연결 대기 중")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }

            Divider()

            VStack(alignment: .leading, spacing: 6) {
                Text("권한").font(.subheadline.weight(.semibold))
                HStack {
                    Image(systemName: model.accessibilityGranted ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(model.accessibilityGranted ? .green : .orange)
                    Text("손쉬운 사용")
                    Spacer()
                    if !model.accessibilityGranted {
                        Button("허용하기") { model.requestAccessibility() }
                    }
                }
                if !model.accessibilityGranted {
                    Text("단축키와 글자 입력 버튼을 쓰려면 시스템 설정에서 zerodeck Agent를 허용해 주세요.")
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Button("시스템 설정 열기") { model.openAccessibilitySettings() }
                        .buttonStyle(.link)
                }
            }

            Divider()

            VStack(alignment: .leading, spacing: 6) {
                Text("페어링").font(.subheadline.weight(.semibold))
                if let code = model.pairingCode, let expires = model.pairingExpiresAt {
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        let remaining = max(0, Int(expires.timeIntervalSince(context.date)))
                        VStack(alignment: .center, spacing: 8) {
                            if remaining > 0, let link = model.pairingLink, let qr = QRCode.image(link.url.absoluteString) {
                                Image(nsImage: qr)
                                    .interpolation(.none)
                                    .resizable()
                                    .frame(width: 210, height: 210)
                                    .padding(10)
                                    .background(.white, in: RoundedRectangle(cornerRadius: 12))
                                    .accessibilityLabel("페어링 QR 코드")
                                Text("아이패드의 zerodeck 앱에서 \"QR 코드로 페어링\"을 누르고 이 코드를 비춰 주세요.")
                                    .font(.caption).multilineTextAlignment(.center)
                                    .fixedSize(horizontal: false, vertical: true)
                            } else if remaining > 0 {
                                Text("이 맥의 네트워크 주소를 찾지 못해 QR 코드를 만들지 못했습니다. 와이파이 연결을 확인해 주세요.")
                                    .font(.caption).foregroundStyle(.orange)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Text(remaining > 0
                                 ? "\(remaining / 60)분 \(remaining % 60)초 남았습니다."
                                 : "QR 코드와 번호가 만료되었습니다. \"새 QR 코드\"를 눌러 주세요.")
                                .font(.caption).foregroundStyle(.secondary)
                            Divider()
                            Text("카메라를 쓸 수 없으면 \"번호로 연결\"에 아래 번호를 입력합니다.")
                                .font(.caption2).foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                            Text(code.chunked())
                                .font(.system(size: 22, weight: .bold, design: .monospaced))
                            Text("번호로 연결할 때는 아이패드 화면의 인증서 확인 값이 \(model.shortFingerprint)인지 확인하세요.")
                                .font(.caption2).foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    HStack {
                        Button("새 QR 코드") { model.showPairingCode() }
                        Button("취소") { model.cancelPairingCode() }
                    }
                } else {
                    Button("새 아이패드 연결") { model.showPairingCode() }
                        .buttonStyle(.borderedProminent)
                }
                if model.devices.isEmpty {
                    Text("페어링된 기기가 없습니다.").font(.caption).foregroundStyle(.secondary)
                } else {
                    ForEach(model.devices) { device in
                        HStack {
                            Circle().fill(device.connected ? .green : .gray).frame(width: 7, height: 7)
                            Text(device.name)
                            Spacer()
                            Button("해제") { model.revoke(device) }
                                .controlSize(.small)
                        }
                    }
                }
            }

            Divider()

            VStack(alignment: .leading, spacing: 6) {
                Text("Claude Code 연동").font(.subheadline.weight(.semibold))
                HStack {
                    Image(systemName: model.claudeLinked ? "checkmark.circle.fill" : "circle.dashed")
                        .foregroundStyle(model.claudeLinked ? (model.claudeNeedsPathUpdate ? .orange : .green) : .secondary)
                    Text(model.claudeLinked
                         ? (model.claudeNeedsPathUpdate ? "연결됨(경로 갱신 필요)" : "연결됨")
                         : "연결되지 않음")
                    Spacer()
                    if model.claudeLinked {
                        if model.claudeNeedsPathUpdate {
                            Button("갱신") { model.linkClaudeCode() }.controlSize(.small)
                        }
                        Button("해제") { model.unlinkClaudeCode() }.controlSize(.small)
                    } else {
                        Button("연결하기") { model.linkClaudeCode() }.controlSize(.small)
                    }
                }
                Toggle("로컬 API 허용(127.0.0.1)", isOn: $model.allowLocalAPI)
                    .toggleStyle(.switch)
                    .controlSize(.small)
                HStack {
                    Image(systemName: model.hookLinked ? "checkmark.circle.fill" : "circle.dashed")
                        .foregroundStyle(model.hookLinked ? (model.hookNeedsPathUpdate ? .orange : .green) : .secondary)
                    Text("아이패드에서 승인")
                    Spacer()
                    if model.hookLinked {
                        if model.hookNeedsPathUpdate {
                            Button("갱신") { model.linkHook() }.controlSize(.small)
                        }
                        Button("해제") { model.unlinkHook() }.controlSize(.small)
                    } else {
                        Button("연결하기") { model.linkHook() }.controlSize(.small)
                    }
                }
                if model.hookLinked {
                    Toggle("아이패드 승인 사용", isOn: $model.approvalEnabled)
                        .toggleStyle(.switch)
                        .controlSize(.small)
                }
                Text(model.hookLinked
                     ? (model.hookNeedsPathUpdate
                        ? "앱 위치가 바뀌어 훅 경로 갱신이 필요합니다."
                        : "Claude Code가 권한을 물으면 아이패드에 허용, 거부 알림을 띄우고 \(model.approvalWaitSec)초 동안 기다립니다.")
                     : "~/.claude/settings.json에 권한 요청 훅을 추가합니다. 다른 설정은 그대로 둡니다.")
                    .font(.caption2).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if let msg = model.hookStatusMessage {
                    Text(msg).font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack {
                    Text("자연어로 버튼, 아이콘, 상태 항목을 관리합니다.")
                        .font(.caption2).foregroundStyle(.secondary)
                    Spacer()
                    Button("명령 복사") { model.copyClaudeCommand() }
                        .buttonStyle(.link).font(.caption2)
                }
                if let msg = model.claudeStatusMessage {
                    Text(msg).font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Divider()

            HStack {
                Text("앱 이용 기록(버튼 순서 개인화)").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("기록 지우기") { model.controller.resetUsage() }
                    .controlSize(.small)
            }
            .help("어떤 앱을 얼마나 썼는지만 이 맥에 보관합니다. 창 제목, 문서, 입력한 글자는 모으지 않습니다.")

            Toggle("스크립트 동작 허용(AppleScript, 셸)", isOn: $model.allowScripts)
                .toggleStyle(.switch)
                .controlSize(.small)
            Toggle("로그인할 때 자동 실행", isOn: Binding(get: { model.launchAtLogin },
                                                      set: { model.setLaunchAtLogin($0) }))
                .toggleStyle(.switch)
                .controlSize(.small)
            if let message = model.launchAtLoginMessage {
                Text(message).font(.caption).foregroundStyle(.orange)
            }
            if let notice = model.corruptConfigNotice {
                Text(notice).font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(model.serverStatus)
                Text("인증서 확인 값 \(model.shortFingerprint) · 설정 버전 \(model.configStore.currentVersion)")
            }
            .font(.caption2).foregroundStyle(.tertiary)

            HStack {
                Text(updateText).font(.caption).foregroundStyle(updateIsError ? .orange : .secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
                if case .available = updater.state {
                    Button("업데이트") { Task { await updater.install() } }.controlSize(.small)
                }
            }
            Toggle("자동으로 업데이트 확인", isOn: $updater.autoCheck)
                .toggleStyle(.switch)
                .controlSize(.small)

            HStack {
                Button("업데이트 확인") { Task { await updater.check() } }
                    .buttonStyle(.link).font(.caption)
                Button("인증서 다시 만들기") { model.recreateIdentity() }
                    .buttonStyle(.link).font(.caption)
                Spacer()
                Button("종료") { NSApp.terminate(nil) }
            }
        }
        .padding(16)
        .frame(width: 320)
        .onAppear {
            model.refreshPermissions()
            model.refreshClaudeStatus()
        }
    }
}

extension StatusMenuView {
    fileprivate var updateIsError: Bool {
        if case .failed = updater.state { return true }
        return false
    }

    fileprivate var updateText: String {
        switch updater.state {
        case .idle: return "현재 버전 \(updater.currentVersion)"
        case .checking: return "확인 중입니다"
        case .upToDate(let v): return "최신 버전입니다 (\(v))"
        case .available(let v, _): return "새 버전 \(v)이 있습니다"
        case .downloading: return "내려받는 중입니다"
        case .installing: return "설치 중입니다"
        case .failed(let m): return m
        }
    }
}

private extension String {
    /// 123456 → 123 456
    func chunked() -> String {
        guard count == 6 else { return self }
        return String(prefix(3)) + " " + String(suffix(3))
    }
}
