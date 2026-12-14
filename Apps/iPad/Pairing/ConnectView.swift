import SwiftUI
import ZeroDeckKit

/// 맥 찾기, IP 주소로 연결, 페어링 번호 입력, 연결 정보
struct ConnectView: View {
    @Environment(AppState.self) private var state
    @Environment(\.dismiss) private var dismiss
    @State private var host = ""
    @State private var port = String(ZeroDeckProtocol.defaultPort)
    @State private var code = ""
    @FocusState private var codeFocused: Bool
    @State private var showScanner = false
    @State private var showManual = false

    private var connection: ConnectionManager { state.connection }

    var body: some View {
        NavigationStack {
            Form {
                statusSection
                if let link = connection.qrLink {
                    qrProgressSection(link)
                } else if case .pairing(let mac, let fp) = connection.phase {
                    pairingSection(mac: mac, fingerprint: fp)
                }
                if !connection.isConnected, connection.qrLink == nil {
                    qrSection
                    Section {
                        DisclosureGroup("번호로 연결", isExpanded: $showManual) {
                            Text("카메라를 쓸 수 없을 때 맥을 직접 고르고, 맥 메뉴 막대 창에 표시된 6자리 번호를 입력합니다.")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                    if showManual {
                        discoverySection
                        manualSection
                    }
                }
                if connection.credentials != nil {
                    Section {
                        Button("페어링 해제", role: .destructive) { connection.forget() }
                    } footer: {
                        Text("이 아이패드에 저장된 맥 연결 정보를 지웁니다.")
                    }
                }
            }
            .navigationTitle("맥 연결")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("닫기") { dismiss() }
                }
            }
        }
        .tint(.deckLit)
        .onChange(of: connection.phase) { _, phase in
            if case .pairing = phase, connection.qrLink == nil { code = ""; codeFocused = true }
        }
        .sheet(isPresented: $showScanner) {
            QRScannerSheet { text in connection.pair(withLinkString: text) }
        }
    }

    @ViewBuilder private var statusSection: some View {
        Section {
            HStack {
                StatusDot(phase: connection.phase, label: connection.statusLabel)
                Spacer()
                if case .connecting = connection.phase { ProgressView() }
            }
            switch connection.phase {
            case .authFailed(let reason):
                Text(message(for: reason)).foregroundStyle(.orange)
            case .certificateMismatch:
                VStack(alignment: .leading, spacing: 8) {
                    Text("맥의 인증서가 페어링할 때와 다릅니다. 맥에서 인증서를 다시 만들었거나 다른 기기가 맥으로 위장하고 있을 수 있습니다.")
                        .foregroundStyle(.orange)
                    Button("이 맥과 다시 페어링") { connection.repair() }
                }
            default:
                EmptyView()
            }
            if let error = connection.lastError {
                Text(error).font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    private var qrSection: some View {
        Section {
            Button {
                showScanner = true
            } label: {
                Label("QR 코드로 페어링", systemImage: "qrcode.viewfinder")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.borderedProminent)
            .listRowInsets(EdgeInsets(top: 12, leading: 16, bottom: 12, trailing: 16))
        } header: {
            Text("맥과 페어링")
        } footer: {
            Text("1. 맥 메뉴 막대의 zerodeck 아이콘을 누르고 \"새 아이패드 연결\"을 누릅니다.\n2. \"QR 코드로 페어링\"을 누르고 맥에 나타난 QR 코드를 비춥니다.\n아이패드의 카메라 앱으로 QR 코드를 비춰도 됩니다.")
        }
    }

    private func qrProgressSection(_ link: PairingLink) -> some View {
        Section {
            HStack(spacing: 12) {
                ProgressView()
                Text(connection.searching ? "맥을 다시 찾는 중입니다." : "\(link.name)와 페어링하는 중입니다.")
            }
        } footer: {
            Text("QR 코드에 담긴 인증서와 맥의 인증서가 같은지 확인한 뒤 연결합니다.")
        }
    }

    private func pairingSection(mac: String, fingerprint: String) -> some View {
        Section {
            TextField("6자리 번호", text: $code)
                .keyboardType(.numberPad)
                .textContentType(.oneTimeCode)
                .font(.system(size: 28, weight: .bold, design: .monospaced))
                .focused($codeFocused)
                .onChange(of: code) { _, value in
                    let digits = String(value.filter(\.isNumber).prefix(6))
                    if digits != value { code = digits }
                    if digits.count == 6 { connection.pair(code: digits) }
                }
            if let message = connection.pairingMessage {
                Text(message).font(.footnote).foregroundStyle(.orange)
            }
            Button("페어링") { connection.pair(code: code) }
                .disabled(code.count != 6)
        } header: {
            Text("\(mac)와 페어링")
        } footer: {
            Text("맥 메뉴 막대의 zerodeck 아이콘에서 \"새 아이패드 연결\"을 누르면 번호가 나옵니다. 맥 화면의 인증서 확인 값이 \(fingerprint)인지 확인하세요.")
        }
    }

    private var discoverySection: some View {
        Section {
            if connection.discovered.isEmpty {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("같은 네트워크에서 맥을 찾는 중입니다.").foregroundStyle(.secondary)
                }
            }
            ForEach(connection.discovered) { agent in
                Button {
                    connection.connect(to: agent)
                } label: {
                    Label(agent.name, systemImage: "desktopcomputer")
                }
            }
        } header: {
            Text("찾은 맥")
        } footer: {
            Text("맥에서 zerodeck Agent가 실행 중이어야 합니다.")
        }
    }

    private var manualSection: some View {
        Section {
            TextField("IP 주소(예: 192.168.0.10)", text: $host)
                .keyboardType(.numbersAndPunctuation)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            TextField("포트", text: $port)
                .keyboardType(.numberPad)
            Button("연결") {
                connection.connect(host: host, port: UInt16(port) ?? ZeroDeckProtocol.defaultPort)
            }
            .disabled(host.trimmingCharacters(in: .whitespaces).isEmpty)
        } header: {
            Text("IP 주소로 연결")
        } footer: {
            Text("사내망이나 공용 와이파이처럼 맥이 자동으로 찾아지지 않을 때 씁니다.")
        }
    }

    private func message(for reason: AuthFailReason) -> String {
        switch reason {
        case .revoked: "맥에서 이 아이패드의 페어링을 해제했습니다. 다시 페어링해 주세요."
        case .unknownDevice: "맥이 이 아이패드를 알지 못합니다. 다시 페어링해 주세요."
        case .identityReset: "맥에서 인증서를 다시 만들었습니다. 다시 페어링해 주세요."
        }
    }
}
